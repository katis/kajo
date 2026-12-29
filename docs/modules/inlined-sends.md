# Inlined sends, part 1: small leaf methods, one level deep

Brief, 2026-12-13, by the main session while the owner was away, from a
reader's facts (`~/kajo-scratch/inlining/v1/facts.md`, 133 facts read at
ac5ac50; each has a file and a line; "fact N" below is that file's).
ADR 0016 (`docs/adr/0016-inlined-sends.md`) is accepted (the owner,
2026-12-11: "Yes, as recommended"). This is its first part: the
compile thread's code runs a small leaf method's body in its caller,
with no frame, and writes the frame only on the way out.

Built and then measured (the owner's direction, decision 100). What
stays: the model first, tests before the code, each failing on the
start or with a broken variant, the gates, a rule written before the
numbers where a rule decides something.

It is built in two parts, each by one build agent, each standing on its
own: **1a** the protocol (what the VM must keep true when one group's
code names a second method), with a test seam and no inlined code;
**1b** the candidates and the code. The split is the tier's core
module's: the protocol first, then its user.

## What the facts changed in the ADR's picture

1. **The model already does what the ADR's point 4 asks; the code does
   not** (facts 49, 108, 109). In the model a worker back from the VM
   always reads its frame's line again. In the code the two poll
   wrappers answer "go on" without reading any line. So 1a adds the
   missing step and switch to the model (a poll that goes on without a
   load) and then makes the code do what the model's default does.
2. **Nothing empties a line under a live frame of its method in
   production today** (fact 69): a forward is refused while a frame
   runs the method, and a method a frame names cannot die. A group
   unbound because a method inlined into it died or was forwarded is
   the first production path that does. What is not ready for it:
   `continue_cold` reads the frame's group with no null test (fact 53);
   a worker looping at polls leaves only for a retired unit's reuse
   (fact 59).
3. **The compile thread cannot find a callee** (facts 22 to 27, 81 to
   86). It keeps no epoch word and reads only a method and what is
   pinned with it. A send names a selector, the facts carry no class,
   method dictionaries are not pinned, and there is no index by
   selector under `--jit hot`. So the worker that asks for a method
   names the callees, from its own lookup caches, through the requests'
   weak slots (ADR point 8's "the methods the workers' lookup caches
   hold").
4. **Only plain sends have a probe in generated code** (facts 20, 129
   to 133). A special send (`=`, `size`, `at:`, `value`, `<` and the
   rest) goes to the VM for anything its inline form does not take. So
   part 1 inlines at plain sends only: `key`, `first`, `yourself`,
   `isString`, `isEmpty`, setters, and the like. `Association>>value`,
   `OrderedCollection>>size`, `Object>>=` and every class-variable read
   (`push_literal Binding; value`, a VM call each time in native code)
   are out of its reach. That is the next part's first candidate, said
   in "Not in this part".
5. **The hot JIT's code is `--full`'s shape** (fact 8): no cold send
   helper, every send the inline probe. The size ceiling and the
   native-sends fixture read `kajo aot`'s configurations, which do not
   inline, so neither moves.
6. **Six places compare a group's hash with one method's** (fact 32).
   Part 1's inlined groups are made by the compile thread and never
   leave the process, so a group's hash stays its method's own and
   those six stand. ADR point 5 (the hash covers what was inlined) is
   for the part that puts inlined code into a module file.

## Part 1a: the protocol

In one sentence: a bound group may depend on other methods; when one of
them dies or is forwarded the group is unbound in that same stop, and
no worker runs an unbound group's code past a stop.

### Step 0 (small, first, each its own commit)

- `continue_cold` tests the group for 0 and leaves through the path a
  failed `nativeResume` takes (fact 53). Its test holds a worker after
  a store's slow half with the line emptied by the seam
  (`VM.unbindNativeForTest`); on the start it must fail (a load from
  address 24, or the trap it meets: by hand if it traps, with the
  message kept).
- The comment at `NativeBinding.swift:43-45` describes the removed C
  generator (fact 125). Correct it, and add a lowering unit test that
  writes one group record and one descriptor and reads them back at the
  offsets Swift's `GroupOffset` and `ModuleOffset` name (the facts
  carry them as constants, or the test reads a fixture both sides
  generate; say which).
- Decision 107's leftover: a forcing test for a loop that started
  interpreted and does not reach its compiled code. Read first why (the
  hand-over at a poll, fact 47), write the test that forces it with a
  hold, not load, and fix it or say exactly what stops the hand-over.
- Decision 110's two leftovers: a token for the host's own save
  (`ShellVM.snapshot(to:)` must take its own image, not another
  Process's nil save), and a progress word for the long byte
  primitives so that `longBytes.runLongWork` waits on progress, not on
  a 120 s clock.
- Decision 114's two leftovers. A `session.open` to a target with a
  standing stop got no reply twice in `DevelopmentAnswersTests` under
  the loaded sanitizer (30 s in decision 102's tier, 60 s in part B's;
  0 of 3 alone each time): when that wait runs out, the failure line
  says where the target stood (connections accepted, lines read,
  requests dispatched, and each live Process's frames from
  `ShellVM.liveProcesses(frames:)`), and the path is read once for a
  lock a stopped Process can hold; no bound is made longer. And
  `scripts/dist.sh checkout <dir>` works when `<dir>` has a space (an
  unquoted command substitution splits it), shown by one checkout made
  under such a path; and `strip -S` on `Prebuilt/lib/libkajo_lower.a`
  (28.1 to 11.0 MB on a copy, its eight entries kept) is tried there:
  kept if a generated Debug app still links, says `engine=jit-hot` and
  `new-check` passes, with the sizes said; dropped with its reason if
  not.

### The model first

`models/Sources/NativeTierModel/`, `docs/models/native-tier.md`:

- A unit's code may name a second method D (the dependency) beside its
  own M. A worker in M's code may run D's inlined body at a send when
  the lookup answers D's content as compiled.
- A new step: a poll that goes on without reading the line (the code's
  behaviour today), behind a switch `pollRechecksAfterStop` whose
  default is the rule: after a stop, a poll reads its frame's line
  before it goes on.
- D may die or be forwarded in a stop while M's group is bound and a
  worker has a frame in it. Rules, each a switch that off finds its
  claim: `depDeathUnbinds`, `depForwardUnbinds`, `publishChecksDeps`
  (a publication reads each dependency's slot again inside its
  participation and drops the group when one no longer names what was
  compiled).
- Claim 3 widens: code runs an inlined body only for the content it
  was compiled from. Claim 5 (a clean entry when reused) covers D's
  entry.
- Sequential consistency as well as the store-buffer model; the state
  counts and the run time into the doc. If the state count passes what
  `just model-check` can carry, say which configuration was cut and
  what it cannot show.

### The code

- **Dependencies.** The bound list keeps, per group, the methods its
  code names besides its own (a raw side table beside `NativeBoundList`,
  no class, no allocation under a stop). Written at the publication,
  inside the publisher's participation, with the line.
- **Death** (`nativeDeathPass`, fact 64): a dependency that is dead
  unbinds every bound entry of its group, in that stop, before any
  entry is reused. **Forward** (`nativeUnbindForward`, fact 62): a
  forwarded source that is a dependency unbinds the same way. The
  seams (`unbindNativeForTest`, `VM.forwardMethods`) follow.
- **The publication** (`publishCompiled`, fact 33): each dependency's
  weak slot is read again and must name the oop that was compiled in;
  a cleared or rewritten slot drops the request, counted.
- **The polls** (facts 49, 57, 59): after a stop (the worker's
  `goOn.stops` moved since the driver's entry), `nativePollSend` and
  `nativePollJump` read the frame's method's line; with no group they
  leave as a stepping Process leaves (the registers saved, the
  interpreter goes on at the poll's pc). `interpret` stays identical;
  the poll's fast path gains one compare, on the slow path only.
- **The verifier** (`verifyNativeNow`, fact 72): every dependency of a
  bound group names a live CompiledMethod with the hash recorded at
  its publication; no bound group lists a method that died or was
  forwarded in this stop; counts agree.
- **The seam for tests:** a publication may be given dependencies by a
  test (the vehicle of part 2's kind), so 1a's rules are driven with
  no inlined code.
- **Counters** on the run line: groups with dependencies, unbound by a
  dependency's death, by its forward, publications dropped for a
  dependency, polls that left after a stop.

### Tests (1a)

Each fails on the start or with its broken variant, and says which.

- A dependency dies with its group bound and a worker parked at a poll
  in the group's loop: the group is unbound in that stop and the worker
  goes on interpreted, right answer. Broken variants as test switches:
  `depDeathKeepsGroup` (the verifier fails), `pollIgnoresUnbinding`
  (the worker stays in unbound code: shown by a counter and by the
  verifier's frame check, or by hand if it traps).
- The same for a forward.
- A publication whose dependency died, and one whose dependency was
  forwarded, between the facts and the publication: dropped. Broken:
  `publishIgnoresDeps`.
- A dependency's entry reused by another method after its death: no
  bound group names it.
- The random programs bound late with a replacing thread, with
  dependencies declared through the seam; a seeded variant for each
  new switch, searched in the gate's budget, with its hits of 200.
- `SwitchTableTests`, `CoreWordRuleTests` and the tally rule have rows
  for what is added.

### The bar (1a)

- `just model-check` with the new rules, each switch off finding its
  claim.
- `interpret` identical instruction for instruction; the checked
  functions that differ named with their reason.
- No interpreted A/B row and no `--jit hot` row slower past the
  start's own spread (the start against itself measured first; the
  loop's place printed on both sides).
- The core tier `failed=0` on the final code commit, the Linux VM
  pieces by hand before it (a protocol changed).

## Part 1b: the candidates and the code

In one sentence: a worker that asks for a hot method names up to four
callees from its lookup caches, and the lowering runs an eligible
callee's body in the caller behind the send's own probe.

- **Candidates.** In `jitAsk`'s caller, before the lock: for each plain
  send of the method, the lines of the worker's two caches that hold
  the send's selector (fact 77: both caches, 2048 lines, scanned once a
  request; other sizes since 2026-12-29: `lookup-step.md`); exactly one
  method among them is the guess. Up to four guesses travel as weak slots of the request (fixed room, no
  allocation under the lock; the slots are the requests' weak list, so
  a death clears one and a forward rewrites it).
- **Eligible** (decided by the compile thread from the callee's own
  facts, read as a requested method's are): no primitive; flags none
  (fact 15: handler, unwind, block, needsHome); no send of any kind but
  the inline arithmetic and comparisons; no `ext` form, closure,
  `thisContext`, super, non-local return or backward jump; at most two
  arguments, no temp beyond them, at most 16 bytes of bytecode. A
  guess that is not eligible is a plain send.
- **The inlined send** keeps the plain send's first steps as they are
  (fact 3): the operands flushed, the poll's test, the send counted,
  the cache probed. Then: the method found is the constant that was
  compiled in, and there is room for its frame (fact 37's check, made
  here so the way out never grows the stack); else the plain send. A
  due poll takes `k_poll_send` and the plain send, as today.
- **The body** runs on values. Its return is a direct tail call of the
  caller's hot function after the send with the result on top (fact
  10's convention; no activation, no return lookup).
- **The way out.** Anything the body's inline forms do not take (a slot
  guard, an arithmetic overflow, a store's slow half) writes the
  callee's frame as an activation would (fact 35: temps, the five
  header words, the caller pc after the send, the operands), then
  calls one new interface slot (15, free: fact 48) that ends in
  `nativeContinue` with the caller's frame as the frame native code
  was in (facts 42, 43): the callee goes on as an ordinary frame, in
  its own code or interpreted, and its return finds the caller by a
  marker. A store's slow half makes the same void call the plain
  store makes, after the frame is written and before the slot. Getters
  and constants first, as a standing commit; setters second.
- **Versions.** The interface version 5 (slot 15, a worker word that
  counts inlined sends in the layout constants); the facts' version 3
  if the text gains the guesses. A flag of the lowering
  (`LOWER_INLINE`), set by the compile thread only; `KAJO_JIT_INLINE=0`
  turns it off for a run.
- **Counters:** sites compiled with a guess, guesses not eligible,
  inlined sends run, sends at an inlined site that took the plain way,
  ways out by cause.

### Tests (1b)

- Lowering unit tests: an eligible and each kind of ineligible callee.
- Each way out reached by holding the state, not by a stress run: a
  read-only receiver at a setter (the error's frames must show the
  callee's frame), a young value into an old receiver, the marking
  barrier, a relocating receiver (the conflict half, as part 5's test
  holds it), an overflowing `squared`.
- A site that turns polymorphic, a callee replaced by an install, a
  callee removed: the next send takes the plain way, right answer.
- Stepping into and over an inlined send; restart and retry of a frame
  written on the way out; a save while a worker loops over inlined
  sends, loaded again.
- The random programs under the hot JIT, with and without the
  replacing thread: they send `rget`, `sget`, `rset:` and `sset:` by
  plain sends (fact 119). Drive them until inlined sends were run (a
  tally of the suite's own; "not sure" in the facts says nobody knows
  that a caller of them is ever compiled).
- Broken variants: no frame written on the way out, the wrong caller
  pc, no room check, the probe's method compare left out.
- `sends` equal to interpreted on the twelve kernels and both images'
  tests under `--jit hot` (the gate `native-jit` asks it already).

### Measured after, and the default

Under a rule written before the numbers
(`~/kajo-scratch/inlining/v1/rule.txt`, the main session's, written
before 1b's agent starts): the kernel's 268 tests and the development
image's tests under `--jit hot`, inlining on against off in one binary
and against the start's binary (both ratios, decision 97's lesson),
wall clock and CPU; the three Smalltalk kernels; inlined sends run,
the share of guessed sites that hit, groups unbound for a dependency.
On by default under `--jit hot` only if the rule reads yes; else an
option, with what the numbers say would make it pay.

## Not in this part

Blocks (the big win for `do:`). Nested inlining. Special sends: a
probe in a special send's fallback, and with it class-variable reads
and the special-selector leaf methods (fact 131, 132): the next part's
first candidate, bounded first on a row since it also touches the
product's size. Type records per call site. Recompiling a method when
its guesses turn out wrong. Inlined code in a module file, a Release
app, the iPhone (ADR point 9). A worker asking again for a method whose
group was unbound (it runs interpreted after; counted).

## Choices this brief builds as recommended

The owner may reverse each.

1. Two parts, the protocol before the code.
2. The poll's look at the line after a stop is always on, not only
   when something was inlined: one rule, the model's.
3. Callees are guessed by the asking worker from its caches, at most
   four a method, once; no index by selector is kept.
4. An inlined group's hash stays its method's own while such groups
   never leave the process.
5. Plain sends only in part 1.
6. Step 0 carries five leftovers of earlier modules that are not
   inlining's (the loop that does not reach its code, the save's
   token, the long byte primitives' progress, what a `session.open`
   with no reply says, `dist.sh` under a path with a space), because
   the next core module is this one.

## Part 1a as built

Built 2026-12-13 by part 1a's build agent, from 52db182. The prompt is
`~/kajo-scratch/inlining/v1/part1a/prompt.md`; every raw file named
below is under `~/kajo-scratch/inlining/v1/part1a/`. Toolchain: swift.org
6.4.2 first on PATH.

### What is not met, said first

- **An interpreted A/B row past the start's own spread: `st-closures`
  at 1 worker, 1.021 and 1.025 in two runs** (the kasm `closures` 1.013),
  at equal instructions, with `interpret` and every checked function on
  the closure path the same. Bisected over the module's commits
  (`ab-bisect/`): every commit up to 759f64c reads 0.996 to 1.001;
  f485685 reads 1.020, and its change is two counters' place (VM
  counters in place of a field of the worker), nowhere on the closure
  path; from 759f64c to f485685 the functions from `EventSink` to
  `StallLog` (`interpret`, `activateClosure`, `pushClosure` among them)
  moved 32 bytes in the aligned build. Not the main loop's address (the
  start padded to the head's `interpret` address reads 0.998), not the
  worker's size (the start with the head's 8 more bytes reads 0.995), not
  the counters' array (f485685 with one more counter reads 1.020); f485685
  with the worker 24 bytes larger reads 1.011. Recorded as the layout's,
  as decisions 105 and 106 found it, the mechanism not shown. The
  `--jit hot` rows are all inside their control's spread.
- **Step 0's loop that started interpreted is not reproduced**: the hold
  shows the hand-over working; what stopped decision 107's loaded runs
  is not established (step 0, item 3).
- **`strip -S` is dropped**: a generated app's Mac Debug build failed to
  link the stripped archive (step 0, item 5).
- **A dead dependency's entry was never seen taken by another method**:
  the reuse test shows the entry freed and named by no group, not reused.
- **The weekly run of 2026-12-14 on b95b63a read `failed=1 (tsan)`** on
  two tests the diff does not reach (a Delay's end test and an app's
  serving test); the core tier on the same commit read `failed=0` (see
  "The tier").

### Step 0

1. **`continue_cold` tests the group for 0** (6925c89). A store's slow
   half whose frame's line has no group leaves for the driver through
   VT_POLL_JUMP with a bit of the pc set (`LEAVE_BIT`, Swift's
   `nativeLeaveBit`): the VM saves the registers at the pc and answers
   nil, as a failed `nativeResume` does; no poll, no new interface slot
   (slot 15 stays free for part 1b). The test
   (`ColdNoGroupTests`) holds a worker after the remember half of
   `Pair>>x:y:`'s first store (a new hook kind, `storeHalfHookKind` 8,
   which parks for a requested stop; the store halves take no registers,
   so the stop's view of that worker is its driver entry's), empties the
   line with `VM.unbindNativeForTest`, releases it: `y` reads 5 and
   `nativeColdNoGroup` 1. On the start with the hook alone the test
   process died of signal 11 (`step0/item1-start.txt`, the seam's diff
   `item1-seam-only.diff`); with the fix `step0/item1-fix.txt`.
2. **The records' offsets** (5d4e47e). The comment at
   `NativeBinding.swift:43-45` is corrected. The lowering names its
   descriptor, group and resume offsets (`MOD_*`, `GROUP_*`, `RESUME_*`)
   and writes the plain words through two functions; the fixture
   `lower/record-offsets.txt` names each offset; the lowering's unit test
   `the_records_offsets_are_the_fixtures` writes a group record and a
   descriptor through those functions and reads them back at the
   fixture's offsets, and `NativeLayoutTests.theRecordOffsetsAreTheFixtures`
   compares `ModuleOffset`, `GroupOffset` and `ResumeOffset` with it. A
   fixture both sides read (the facts carry no such constants). With
   `group.unit` changed to 48 in the fixture both tests fail
   (`step0/item2-broken-fixture.txt`); `lower-test` reads 23 of 23.
3. **A loop started interpreted** (8136d35). `LoopHandOverTests` forces
   the case with a hold, not load: no compile thread, the loop runs
   interpreted until its worker asked for its method, then the test
   publishes it (`VM.compileNativeNext`) and waits for the loop to reach
   its code. It does, by the hand-over at a budget check or at the resume
   after a preemption, with no stress, a preemption at every budget
   check and a stop at every one, alone and beside twelve busy loops (6
   of 6; `step0/item3-run1.txt`, `item3-loaded.txt`). **Not reproduced**:
   the hold does not show decision 107's case, and the test passes on
   the start too (it changes no product code). What decision 107's two
   loaded runs read was no native code run in the whole serving VM for
   60 s (`entered=0 nativeSends=0 toNativeAtPoll=0` with 15 and 19 groups
   bound, `~/kajo-scratch/jit-serving/step1/loaded-3.txt`,
   `loaded-4.txt`), which no rule of the per-frame hand-over explains.
   What stops the hand-over there is not established.
4. **The host's own save** (2ddbc82). `ShellVM.snapshot(to:)` takes a
   token (`SavedImages.claim`, a SmallInteger no program reads) and
   passes it to the save primitive in place of a name; the primitive
   takes it only while the host waits for it and hands the image to that
   token alone (`deliver`, `take(token:)`); another Process's
   `snapshot: nil` goes where any nil save goes. The test
   `theHostsOwnSaveWritesItsOwnImage` makes another Process's nil save
   after the token is taken (the seam `ownSaveSeamForTests`) and marks the
   images apart by a Process forked after it that holds an AnswersSample:
   on the start with the seam alone the host wrote the other Process's
   image (`samples=0`, `step0/item4a-start.txt`); with the token
   `samples=1`.
   **The long byte primitives' progress word** (f048527): the counter
   `byteChunks`, one relaxed add per chunk in `byteWorkPoll`, is one of
   the progress wait's words, and `longBytes.runLongWork` waits on the
   VM's progress (`waitAllTerminatedOnProgress`) where it waited on a
   120 s clock. With a quiet bound of 2 s by hand and the word left out
   the wait fails QUIET (one slice and nothing else moves while the
   primitives run, `step0/item4b-without-word-quiet2.txt`); with it the
   longest quiet stretch is 0.0 s (`item4b-with-word-quiet2.txt`).
5. **A `session.open` with no answer** (f72c882). The server counts
   lines read and lines handed to the image (`ServerStats.linesRead`,
   `posted`); `RunningTarget.session` and the later client of
   `anErrorWithNoClientStopsAndALaterClientFindsIt` record, when the
   open's wait runs out, the server's counters and each live Process
   with its frames (`targetStanding`, `VM.liveProcesses` read on a thread
   of its own, 30 s at most). No bound is longer. By hand,
   `KAJO_OPEN_NO_REPLY=1` makes the wait run out at once and prints the
   line (`step0/item5a-byhand.txt`). The path read once for a lock a
   stopped Process can hold (the kernel at 52db182): `Debugger
   class>>park:` and `stop:ifFull:` take the Debugger's lock only to
   register; `parked:` takes DevProtocol's lock only in `takeReplyOf:`;
   the stopped Process waits in `DebugStop>>serve` outside both;
   `DevSession>>info` copies the stops under the Debugger's lock and
   reads each stop's `noted` summary, which waits for nothing. A stopped
   Process holds no lock session.open's answer takes while it waits.
   **`dist.sh checkout` under a path with a space** (181dd2a): the
   command substitution that names the CLI's bin path is quoted (zsh
   splits an unquoted one at a space: `step0/item5b-zsh-probe.txt`), and
   one checkout made under `.../space dir/kajo checkout` ended rc 0
   (`step0/item5b-dist-space.txt`, its `dist.log` kept, the checkout
   removed). **`strip -S`** of `Prebuilt/lib/libkajo_lower.a` was tried in
   `build_cli` (181dd2a), its eight entries kept: 28 080 824 bytes to
   11 027 856. It was **dropped** (ca9d9ec): with it new-check's
   `macos-debug` row failed to link the archive (duplicate Rust
   symbols, `runs/new-check-2-macos-debug.log`); without it `just
   new-check` passes (`runs/new-check-3.txt`). (Its first run,
   `new-check.txt`, failed on two unused results of the new code, which
   2b1dc54 marks discardable.)

### The model

`docs/models/native-tier.md`, "Part 1a of inlined sends" (51ab50c,
before any protocol code): the configuration switch `dependency`, four
configurations (`depAndForward` 342 300 states, `depAndDie` 684 600,
`depCompileAndForward` 245 890, `depCompileAndDie` 491 780; 91 494 to
209 360 under sequential consistency), the poll as the code has it and
the rule `pollRechecksAfterStop`, and the rules `depForwardUnbinds`,
`depDeathUnbinds` and `publishChecksDeps`, each off finding claim 3
(and claim 5 in the death configurations for two of them); `just
model-check` 93 tests in 70 s (`model/model-check-1.txt`). The earlier
configurations keep their state counts.

### The code

- `Sources/KajoVM/Native/NativeDeps.swift` (new): the declaration seam
  (`VM.declareNativeDependencies`: each dependency a slot of the
  requests' weak list, `NativeDepDeclaration` under `requestLock`), the
  publication's check (`publicationDeps`: the slots read again inside
  the participation; a cleared or rewritten slot drops the request,
  `nativeDepPublishDropped`), the record (`NativeBoundList.deps`, oops
  and hashes, written with the line), the death and forward unbinding
  (`nativeDepDeaths` from `nativeDeathPass`, `nativeDepForward` from
  `nativeUnbindForward`; the dependencies a stop found gone are left in
  `depsGone` for that stop's verifier), the verifier's checks
  (`verifyNativeDeps`, from `verifyNativeNow`) and the poll's rule
  (`nativePollMustLeave`).
- The polls (`nativePollSend`, `nativePollJump`): after a stop
  (`goOn.stops` moved since the driver's entry), native code leaves for
  the driver when the frame's line is empty or a group was unbound since
  this worker last looked (`NativeUnitsShared.unbinds`, an `Atomic`
  bumped in `unbindBound`, against the worker's `nativePoll.unbindsSeen`);
  at a send the pc is rewound and the driver runs the send again. The
  rule is broader than the brief's "with no group": a frame whose method
  was unbound and bound again to a new group meanwhile also leaves, since
  a poll cannot tell which group's code it runs.
- `unbindNativeForTest` follows a dependency; `VM.forwardMethods` goes
  through `becomeForward`, which does.
- Switches: `NativeDepTestSwitches` behind `NativeTierConfig`
  (`depDeathKeepsGroup`, `depForwardKeepsGroup`, `publishIgnoresDeps`,
  `pollIgnoresUnbinding`). In `NativeTierTestSwitches` first, they changed
  43 checked functions (the larger struct copied in `stopWorld`,
  `enterVM`, `parkLocked`, `gatherRoots`), as part 2b's five had; moved
  (759f64c).
- Counters on the run line: `nativeDepGroups`, `nativeDepUnboundDeath`,
  `nativeDepUnboundForward`, `nativeDepPublishDropped`,
  `nativePollsLeftAfterStop`, `nativeColdNoGroup`.
- `Worker.nativePoll` (`NativePollCounters`) is the worker's last field.

### Tests

- `DependencyTests` (6 tests, 12 cases; `runs/dep-tests-2.txt`): a
  dependency of `depSpin:` (a loop with no send, so the poll is its only
  way out) dies or is forwarded while worker 1 runs its compiled loop:
  the group is unbound in that stop, the worker leaves at its next poll
  and the loop finishes interpreted, the verifier silent. Broken:
  `depDeathKeepsGroup` and `depForwardKeepsGroup` (the verifier at that
  stop: "names dependency ..., which died or was forwarded in this
  stop"); `pollIgnoresUnbinding` (the worker stays inside native code
  with its group unbound, 1 801 and 1 825 polls counted, none left). A
  publication whose dependency died or was forwarded before it is
  dropped; `publishIgnoresDeps` binds it naming a freed entry, which the
  verifier at the next stop reports. The dead dependency's entry: no
  bound group names it after its death; with `depDeathKeepsGroup` one
  does. **Not shown**: another method was never seen to take the dead
  dependency's entry (5 000 copies of a decoy, none landed there), so
  "reused" is the entry freed, not taken again.
- `randomProgramsAgreeWithTheirModelWithDependencies` (four
  configurations, ten seeds each, tallies of their own;
  `runs/suites-2.txt`): the tasks and the root name the four helpers;
  50 groups with dependencies a configuration, all 50 unbound by a
  helper's death while the programs ran, every answer the model's. The
  replacing step waits for the declarations to be used first (a round
  before the publications dropped all 50 in the first run). Not under
  `perturbed` (its programs end before the publications).
- Seeded variants (hits of 200, `runs/seeded-search-*`):
  `depDeathKeepsGroup` 200, `depForwardKeepsGroup` 200,
  `publishIgnoresDeps` 200, `pollIgnoresUnbinding` 150, each first at
  seed 1; the keep variants publish first (racing the event, 0 of 200:
  the walk ran the event first every time). Two gate seeds found again:
  `nativeRequestReadOutside` 11 of 200, first at 16 (the new read under
  the requests' lock is a point); `nativeReuseOnStopEpoch` read 0 of 200,
  because a poll after the unbinding stop now leaves and stores the code
  epoch word, so its scenario turns that leave off in both arms (22 of
  200 again, `nativeReuseWithoutCodeEpoch` 81). `scripts/seeded.sh` by
  hand: ok (`runs/seeded-gate-3.txt`).
- The native-loop retirement test's broken variant turns the new leave
  off too, and its assertion counts either leave.
- Rows: `SwitchTableTests` (the new struct and its four switches),
  `CoreWordRuleTests` (`NativeUnitsShared.unbinds`), the tally rule
  (five tallies).

### The disassembly diff

`~/kajo-scratch/native-tier-core/part3/scripts/disasm-diff.sh`, the start
against the final code commit ca9d9ec (`runs/disasm-4/list.txt`, 19:59
against the commit's 19:29; f485685's `disasm-3` read the same): 411 checked functions, 402
the same, `interpret` among them (1 543 lines); 9 differ, each for a
reason of this part: `nativePollJump` (the leave bit, the new leave),
`nativePollSend` (the new leave), `nativeStoreBarriers`,
`nativeStoreConflict`, `nativeRemember` and their three `@objc` thunks
(the store halves' test hook, one load and a branch), and
`Interpreter.init(image:)` (two more stores: `Worker.nativePoll`'s
initial value); two unpaired (`nativeLeaveBit`'s addressor,
`storeHalfHookAt`). The first run, with the dependencies' switches still
in `NativeTierTestSwitches`, read 43 different (`runs/disasm-1/`).

### The A/B

The start against itself first (`ab-control.txt`, a `git clone --local`
at 52db182 running its own `scripts/ab.sh`): 1 worker 0.994 to 1.009, 8
workers 0.901 to 1.111. The head (`ab-head.txt`, the working tree at
a20cfcf against 52db182): every row inside that spread but **`st-closures`
at 1 worker, 1.021** (cycles 1.022, instructions 1.000); a second run of
the closure rows (`ab-head-2.txt`, seven runs) read `st-closures` 1.025
and the kasm `closures` 1.013, `fib` and `sends` 1.003. The loop's place:
start `interpret=0x...dbe0`, head `0x...df20`, both at 32 mod 64 (moved
832 bytes). **The main loop's place is not the cause**: the start with
two dead functions that put its `interpret` at the head's very address
(`ab-pad/pad.diff`, never committed) read `st-closures` 0.998 and
`closures` 1.000 of the start, where the head read 1.019 and 1.014, in
three arms interleaved over seven runs (`ab-pad/table.txt`). The cause
is not established. Bisected (`ab-bisect/round*.txt`, the start's A/B binary
against each commit's own aligned build, five runs): 2ddbc82 0.999,
f72c882 1.001, 52ce9f8 0.996, 759f64c 1.000, f485685 1.020, ca9d9ec
1.026. f485685 moved the functions from `EventSink` to `StallLog` 32
bytes against 759f64c (`ab-bisect/syms-*.txt`); arms on it: one more
VM counter 1.020, the worker 24 bytes larger 1.011; on the start: the
worker 8 bytes larger 0.995 (`ab-worker/table.txt`).

`--jit hot` rows (`scripts/abjit.sh`, the A/B's own binaries and images
under `kajo run --jit hot`, each side with its own lowering): the start
against itself 0.967 to 1.025 at 1 worker and 0.902 to 1.062 at 8
(`ab-jit-control.txt`); the head every row inside it (1 worker 0.990 to
1.012, 8 workers 0.854 to 1.054; `ab-jit-head.txt`).

### By hand

- `just model-check`: 93 tests in five runs, rc 0, on the final code (`runs/model-check-final.txt`; the models package is unchanged since 51ab50c).
- The seeded gate (`scripts/seeded.sh < /dev/null`; under `script` with a
  socket as stdin it fails at once): ok, 17 tests, `runs/seeded-gate-3.txt`.
- The new suites under the sanitizer beside twelve loops
  (`runs/tsan-load-new-2.txt`): 20 tests, rc 0, no report, 12 of 12 loops
  alive, every new margin under a tenth of its bound. The first run
  (`tsan-load-new.txt`) reported seven races, all one: a test read the
  worker's own struct of poll counters while the worker ran; the counts
  became VM counters (f485685).
- The new suites in a release build (`runs/release-new.txt`): 17 tests, rc 0.
- The Linux VM pieces (`runs/linux.txt`): `vm-tests` and `vm-tests-load`
  failed one test each, the new random suite under `stopEveryPoll`
  (`nativeReturns=0`: every task's group unbound by the first round and
  every poll after a stop leaving); a20cfcf asserts sends there and not
  returns. Again on a20cfcf (`runs/linux-2.txt`): `vm-tests` and `vm-tests-load` rc 0, 685 tests each, 12 of 12 loops alive, no sanitizer report (`runs/linux-2.txt`, the logs in `runs/linux-2/`).
- The whole suite through `scripts/test-bundles.sh` on 3f58e43, plain
  (`runs/bundles-plain.txt`: 674, 10, 2, 251 and 42 tests, rc 0) and
  under the sanitizer beside twelve loops (`runs/bundles-tsan.txt`: the
  same counts, rc 0, no report, 12 of 12 loops alive, every shard's
  tests whole, `KAJO_TEST_SIZE` unset); `scripts/margins.py` over both
  marks no row THIN or PAST.
- `scripts/check-tier-test.sh` (a script under `scripts/` changed):
  265 checks, ok (`runs/check-tier-test.txt`).
- `scripts/dist.sh checkout` under a path with a space: rc 0 (step 0).
- `just new-check` (strip -S): the first run failed on two unused results (fixed, 2b1dc54), the second on the stripped archive (dropped, ca9d9ec), the third ok (`runs/new-check-3.txt`).

### The tier

The core tier on b95b63a (the final code commit is ca9d9ec; the
commits after it are docs only), started 06:14 on 2026-12-14 after the
weekly run's end, under a clause written first (`tier-clause.txt`):
**`failed=0` in 10 121 s**
(`~/kajo-scratch/inlining/v1/part1a/check/gates.log`; the last core tier,
`~/kajo-scratch/image-save-path/check-2/`, 10 647 s). Gate times against
it: `swift-test-load` 601 s (856), `tsan-load` 3 399 s (3 415), `seeded`
44 s (239: its build was cached from the by-hand runs, 1 s, and its 17
tests ran), `new-check` 389 s (307), `linux` 1 286 s (1 233), the rest
within a few seconds. The test gates: 674, 10, 2, 251 and 42 tests in
each of `swift-test-load` and `tsan-load`, no sanitizer report;
`margins.md` marks no row THIN or PAST. The tier's A/B reads
`st-closures` at 1 worker 1.021 again (the third run; the loop at
`0x...df20` against `0x...dbe0`, both 32 mod 64). The matrices passed
(`matrix-mac` 819 s, `matrix-iphone` 939 s).

The weekly run of 2026-12-14 (`~/kajo-weekly/2026-12-14/`) tested b95b63a
too: `failed=1 (tsan)`, the plain sanitizer gate at full size, on two
tests the module's diff does not reach:
`DelayEndTests.aDelayPendingWhenTheVMEndsDoesNotTouchIt` (a 2 s Delay
must still be pending when the VM ends; the test's line took 2 325 s in
that shard and the three expectations that fail are the ones a timer
fired before the end makes fail) and
`AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken` (no
reply to an `evaluate` in 60 s after a `session.open` answered in
0.2 s). Read, not counted (the tier's own sanitizer gate passed both,
and the clause counts only the tier's failures); cause not established.
The weekly's margins mark one row PAST, the tools tag test's
`tagProbeRemoved.quiet` at 64.4 of 60 s in `tsan-load` (that gate
passed), not this module's.

### Deviations

- The model was written and committed before step 0 (the prompt's
  order is step 0 first); no protocol code came before it.
- `continue_cold`'s way out is VT_POLL_JUMP with a bit of the pc, not a
  new slot: slot 15 stays part 1b's.
- The poll leaves after a stop when the line is empty **or** any group
  was unbound since the worker last looked, not only "with no group": a
  poll cannot tell which group's code it runs, and a method unbound and
  bound again meanwhile must not run its old group's code.
- The dependencies' test switches are a struct of their own
  (`NativeDepTestSwitches`), not fields of `NativeTierTestSwitches`.
- The native-loop retirement test changed: its broken variant turns the
  new leave off too, and its assertion counts either leave; the seeded
  scenario of `nativeReuseOnStopEpoch` and `nativeReuseWithoutCodeEpoch`
  turns the new leave off in both arms.
- The random suite with dependencies runs four configurations, not
  `perturbed`, and its replacing step waits for the declarations to be
  used; under `stopEveryPoll` it asserts native sends but not returns.
- The keep variants' seeded scenario publishes first.

### What part 1b should know

- Declare dependencies where the compile thread reads the facts: a
  request's guesses become `NativeDepDeclaration`s (slots of the weak
  list) taken inside the facts' participation, and `publicationDeps`
  already reads them at the publication. The seam
  (`VM.declareNativeDependencies`) declares for a method's next
  publication by oop; part 1b's guesses travel with the request.
- `publishCompiled` and `publishNext` both check dependencies; the bound
  list's `deps` holds oops and hashes; `nativeDepDeaths` runs in every
  death pass, `nativeDepForward` in every forward.
- After any unbinding stop every worker in native code leaves once at
  its next poll (`nativePollsLeftAfterStop`); with inlined code that is
  the way out of a stale inlined body between polls.
- Slot 15 is free; the leave bit 62 of VT_POLL_JUMP's pc is taken.

## The main session's check of part 1a

2026-12-14, while the owner was away, under
`~/kajo-scratch/inlining/v1/part1a/verify/rule.txt` (written before the
agent started). The runs are `verify/w.sh` and its outputs.

- **W1.** The hand-back read against the brief item by item: every item
  has a line. Not by the brief's letter: the side table is a Swift
  dictionary of arrays (the brief: raw, no allocation under a stop).
- **W2.** `just model-check` on the final code: 93 tests, rc 0
  (`verify/w2-model-check.txt`). Each rule's test turns its switch off
  and expects its claim.
- **W3. The code read whole.** One finding, a reading with no test: the
  rule holds at polls only. `nativePollSend` and `nativePollJump` leave
  after a stop when the line is empty or any group was unbound since
  the worker last looked. The other wrappers (VT_INVOKE, VT_SPECIAL,
  VT_EXEC, VT_OVERFLOW, VT_DNU, and VT_PRIM after a stop) answer through
  `nativeContinue`, whose "go on inline" asks only that the line names
  some group. A worker parked in one of them across a stop that unbinds
  its method for a dependency, with the method published again before
  the wrapper returns, goes on in the old code; from there `k_prim`,
  the activation primitives and the block fallback take a resume index
  baked into the old code, which names a trap if the old unit retired.
  The native return and the interpreter's return are safe: both find
  the code through the line. The model's wrapper is a poll and resumes
  through the group it read, so the model does not have this path.
  Nothing in the product declares a dependency yet. Also read: a
  declaration keeps its method's raw oop across stops (the seam only);
  the death pass and the forward both reach the new table through the
  two hooks every collection uses; `unbindBound` removes a method's
  dependencies with its entry.
- **W4.** The new suites once, debug (`verify/w4-suites.txt`): 16 tests
  in 3 suites and the save test, rc 0; the broken variants' lines read
  in that run.
- **W5.** The disassembly diff on ca9d9ec (`verify/w5-disasm/list.txt`):
  411 compared, 402 the same, 9 differ, 2 unpaired, the agent's list.
- **W6.** The tier's files: `failed=0`, every `leftover=0`, the commit
  b95b63a (docs only after ca9d9ec, by `git diff --stat`), no THIN or
  PAST, the A/B beside the control's, both loops at 32 mod 64, the
  matrices' bar columns beside the last tier's.
- **W7.** The weekly run: b95b63a, `failed=1 (tsan)`, the two tests as
  the agent says; and no device was measured ("devices: none attached"),
  which its summary does not say.
- **W8.** Step 0's failing runs read from `step0/`; the no-reply line
  forced once (`verify/w8-open.txt`).
- **W9.** The doc's hunk is after the brief's last line and the brief's
  text is unchanged; no process left; the tree clean; no secret in a
  kept file.
- **Not verified**: the finding of W3 by a test; the agent's sanitizer,
  release, Linux and seeded runs (read, not repeated); why the bar
  report counts 7 `hog` rows on the iPhone.

## Part 1b as revised after part 1a

2026-12-14, by the main session while the owner was away, from decision
115. "Part 1b: the candidates and the code" above stands; this section
adds its step 0 and changes what part 1a's result changes. Where the
two differ, this section decides.

### Step 0 (first, each item its own commit, before any inlining code)

1. **The rule at the other wrappers** (decision 115's finding; a
   reading so far). The polls leave after a stop that unbound a group.
   Every other wrapper answers through `nativeContinue`, which goes on
   inline in the code the worker is in whenever the frame's line names
   a group. So a method unbound for a dependency and published again
   while a worker is parked inside a primitive, a special send, an
   instruction the VM runs, an overflow or `doesNotUnderstand:` goes on
   in its old code, and from there `k_prim`, an activation primitive
   and the block fallback take a resume index baked into the old code.
   - The model first: in the dependency configurations the method may
     be requested and published a second time after its group was
     unbound, and a wrapper that is not a poll goes on in the code it
     is in when the line names a group (the code's "go on inline"),
     each behind a switch. The rule off must find claim 3. Say what
     the model shows about the poll's broader rule once the new rule
     is in (needed still, or a second net).
   - The forcing test before the fix: a worker held inside a wrapper
     (the hook kinds exist) while a stop unbinds its method for a
     dependency; the test publishes the method again; the worker is
     released. On the start it goes on in the old code: shown by a
     named check or a counter, or by hand with the trap's message kept
     when the old unit retired.
   - The fix. Recommended: a method whose group was unbound while a
     frame may run it (for a dependency, or by the seam) is not
     published again before the code epoch has passed that stop, as a
     retired range is not given out before it; its requests wait as a
     request for a holder with live groups waits. No new load or
     compare in `nativeContinue` (decision 92: one cost `st-closures`
     a quarter of its cycles). If the model or the code shows this is
     not enough, or another rule is cheaper, say which and why.
2. **A dependency's dependents by index.** `nativeDepForward` scans
   every group's dependencies for each forwarded object. Keep an index
   from a dependency to the methods that name it, written and cut with
   `deps`. Measure the final mark's walk with 3560 bound methods of
   four dependencies each (by the seam) beside decision 89's 9.3 µs,
   and a forward of 1000 objects.
3. **The weekly run says when it measured no device.** On 2026-12-14
   its log read "devices: none attached" (the devices were listed
   "available (paired)", the script asks for "connected") and its
   summary said nothing. `scripts/weekly.sh`: a device the tools list
   as connected or as available and paired is tried; a run that was to
   measure devices and measured none says so in the summary's first
   lines and counts as a failed step (`devices`) in its last log line.
   `scripts/check-tier-test.sh` gets the checks, with a stand-in for
   the device list. Read first why the state read as it did, if it can
   be read without driving a device.
4. **The Delay's end test makes its own order.**
   `DelayEndTests.aDelayPendingWhenTheVMEndsDoesNotTouchIt` arms a 2 s
   Delay and ends the VM; under the plain sanitizer at full size the
   test's thread was slower than the Delay (the weekly run of
   2026-12-14). A round in which the Delay was due before the end is
   void and is run again with a longer Delay; the assertion is
   unchanged; the line says the rounds.
5. **A request with no reply says where the target stood, whatever the
   request.** The third no-reply was an `evaluate` in `AppServingTests`
   (60 s, after a `session.open` answered in 0.2 s). The line part 1a
   built for `session.open` is printed by the tests' clients for any
   request that runs out, for every kind of target the tests start
   (the headless target, the app's serving half). No bound is longer.
6. **One reading.** The tools tag test printed `tagProbeRemoved.quiet`
   at 64.4 of 60 s in the weekly `tsan-load` and passed. Read why a
   quiet stretch past its bound passes, and say; fix it if the bound
   is not enforced.

### What part 1a changes in the candidates and the code

- **Dependencies travel with the request.** A request's guesses are
  weak slots of the requests' list (as the brief has them). At the
  facts' read the compile thread decides which guesses are eligible;
  those compiled in are the group's dependencies, and their slots stay
  taken until the publication, where `publicationDeps` reads them
  again. The declaration keyed by a method's raw oop
  (`NativeDepDeclaration`, the seam) goes, or stays for tests keyed by
  the request; no raw oop of a method is kept across a stop outside a
  weak slot or the bound list.
- **The way out's slot** is 15, still free. Bit 62 of VT_POLL_JUMP's
  pc is `continue_cold`'s; do not reuse it.
- **An inlined body holds no poll and no call that can stop** (the
  eligibility rule: no backward jump, no send but the inline
  arithmetic and comparisons). Its only way back to the VM is the way
  out, which writes the callee's frame first, so after any VM call the
  frame on top is the callee's own and `nativeContinue` reads the
  callee's line. Say in the doc, for each VM call an inlined body can
  make, which frame is on top when it returns.
- **After any unbinding stop every worker in native code leaves once
  at its next poll** (part 1a). With step 0's rule that covers the
  caller's code between sends.
- **The verifier**: every dependency of a bound group is an eligible
  guess that was compiled in; a group with inlined sends and no
  dependency recorded is a failure.

### Tests added to the brief's list

- The forcing test of step 0, item 1, and a seeded variant for its
  switch with its hits of 200.
- A callee replaced by an install while a worker is held on the way
  out of its inlined body, and while a worker is held in a primitive
  called from the caller: right answer, the old body never run after
  the stop (a counter in the test's own callee, or the verifier).
- The random programs: a tally that inlined sends were run and that a
  group was unbound for a dependency while they ran.

### The bar (1b)

- `just model-check` with the new rule, its switch off finding its
  claim.
- `interpret` identical instruction for instruction; the checked
  functions that differ named with their reason.
- With inlining off (`KAJO_JIT_INLINE=0`) no `--jit hot` row is slower
  than the start past the start's own spread, and no interpreted A/B
  row is (the start is 1a's head, so `st-closures` is compared with
  itself).
- What `kajo aot` writes for the kernel image is the start's byte for
  byte in each configuration, but for the interface version's word;
  the native-sends fixture and the size ceiling do not move.
- An older module is refused at the bind (the interface version 5).
- The core tier `failed=0` on the final code commit, the Linux VM
  pieces by hand before it.
- The default is decided by `~/kajo-scratch/inlining/v1/rule.txt`
  (written before the agent starts, its time and hash beside it), run
  by the agent after the tier's code is final; on by default under
  `--jit hot` only if it reads YES.

### Choices this section builds as recommended

The owner may reverse each.

1. Part 1b is one part with its step 0, built by one agent; setters
   come after getters, constants and arithmetic, each a standing
   commit.
2. The fix of step 0, item 1 is a rule at the publication, not a check
   in `nativeContinue`.
3. A weekly run that was to measure devices and measured none counts
   as a failed step.
4. Step 0 carries four leftovers that are not inlining's (the weekly
   run's devices, the Delay's end test, the no-reply line, the tag
   test's margin).

## Part 1b as built

### What is not met, said first

- **The tier read `failed=1`** (`check-2/`, f979e58, code 575d635, 11 289
  s): `tsan-load`, one test the part did not write,
  `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken` (no
  reply to `evaluate` in 60 s; its line, which step 0's item 5 made say
  where the target stood, names a main Process ready at `View>>set:to:`
  and never run). Counted under a rule written first (`thin/rule.txt`):
  its suite alone under the sanitizer beside twelve loops, 0 of 3 on the
  head and 0 of 3 on the start; not reproduced alone, not shown to be the
  part's. The part's change to that file registers the target's standing
  for the failure line and nothing else. The tier was not run again.

- **The default stays off.** The rule (`~/kajo-scratch/inlining/v1/rule.txt`,
  sha256 `440eb9504551f5ffad8fffe833033187cabea231dbf782ba2eb6d9f59544d079`,
  not changed) reads NO on the final code (run2, d8a7bca): no gain on the
  kernel's tests (CPU 1.009 of inlining off, wall 0.990, both inside the
  bound of 1.5 percent) or on the development tests (CPU 1.027), and
  clause C fails on the development tests' CPU against the start (1.041
  against a bound of 1.033) and on `st-ivars`'s wall clock (1.020 against
  1.015, a row where no send is inlined). Inlining runs 13.9 million
  inlined sends a kernel-tests launch and buys nothing measurable there.
  `KAJO_JIT_INLINE=1` turns it on.
- **The rule ran twice.** run1 was on 5075147, where a callee with the
  source map's flag (every method the Smalltalk compiler makes) was
  refused; reading run1's refusals (`flags:378`) found it, d8a7bca fixes
  it with a test that fails on 5075147's lowering, and run2 is on the
  final code. Both read NO. run2 was decided to be run before its numbers
  existed, and the reader, the arms and the rows did not change.
- **The way out redoes a store whole in the VM** (the store's slow
  halves and every other way out continue the callee's frame at the
  instruction not taken), where the brief had the plain store's void call
  after the frame is written. One mechanism for every way out; a store
  done twice with one value.
- **The death pass stays by groups** (step 0 item 2): the index serves
  the forward only; the death walk read 3 to 7 microseconds against the
  index's 16 to 34.
- **The `kajo aot` objects are not byte for byte the start's**: the
  method hash covers the interface version, which moved to 5. Built
  again with the start's word in the hash (a scratch build, never
  committed), each configuration's object differs in 17 bytes, the layout
  hash's words and nothing else (`runs/aot/cmp-hash4.txt`).
- **Two broken variants crash and are by hand** (`KAJO_INLINE_BROKEN`):
  no frame written traps (signal 5); no room check did **not** crash in a
  recursion 3000 deep (8870 ways out, answer right): the stack's guard
  past its end and the frame's reserve absorbed it, so that variant shows
  nothing; the room check's need is argued, not shown.
- **Where every send's poll is due** (`preemptEveryPoll`,
  `stopEveryPoll`) no inlined body runs: the due poll takes the plain
  send before the probe. The random suites assert only answers there.
  Under `collectEveryAllocation` with the replacing step 200 to 300 seeds
  ran no inlined send.
- **Not run**: a device; a whole tier with inlining on (it is off); the
  inlined sites' disassembly is of the lowering's unit test facts (their
  constants are the test's, not a VM's), not of code from a running VM.
- **A/B rows at 8 workers** outside the control's own spread in both
  directions on the `--jit hot` rows (`storeheavy` 1.049, `sends` 1.048
  against a control whose own `st-sends` read 1.201); at 1 worker `arith`
  read 1.028 and 0.986 in a second run of nine. `interpret` identical.

Built 2026-12-14 by part 1b's build agent, from 493e0e5. The prompt is
`~/kajo-scratch/inlining/v1/part1b/prompt.md`; every raw file named below
is under `~/kajo-scratch/inlining/v1/part1b/`. Toolchain: swift.org 6.4.2
first on PATH. This section is written as the part goes; what is not met
comes first once the part is measured.

### Step 0

1. **The rule at the other wrappers.** The model first (9771cc9,
   `docs/models/native-tier.md`, "Part 1b of inlined sends, step 0"): the
   configuration switch `wrapperGoesOnInline` (every wrapper returns as
   `nativeContinue` does: after a stop a line that names any group keeps
   the worker in the unit it is in) and the rule
   `republishAfterCodeEpoch` (a publication of a method unbound for a
   dependency waits until every worker that was not done at that stop
   passed a point outside native code; meanwhile it is deferred). Four new
   configurations of 200 034 to 592 888 states (65 557 to 157 486 under
   sequential consistency); the rule off finds claim 3 in all four (a
   worker inside a wrapper at the unbinding stop comes back after M's
   second publication, finds the line naming the new unit, goes on in the
   old one and runs D's body for D's old content); with the rule on, the
   poll's broader rule of part 1a is a second net and its read of the line
   after a stop is still needed. `just model-check` 96 tests in 71 s
   (`model/model-check-1.txt`). The dependency configurations already let M
   be published a second time (the publisher takes a second request
   whenever M is not bound): the brief's "may be published a second time"
   needed no new step.
   The forcing test (`RepublishTests`, the compile thread's steps driven
   by the test, `--jit hot` with no threshold reached): `loopP:` and
   `spin:` compiled in one batch (their unit keeps a live group and never
   retires, so no trap is met), `loopP:` naming `f5:` by the seam; worker 1
   is held inside `pid:`'s primitive wrapper; `f5:` is forwarded; the test
   asks for `loopP:` again and runs a compile step. On 493e0e5 with the
   test alone: `republishedInside=true` and `leftAfterStop=1` (the worker
   went on in its old code and a poll after the stop left it;
   `step0/item1-start.txt`). The fix (the model's rule, as the brief
   recommends): the stop that unbinds a method for a dependency or by the
   seam remembers the code epoch E of that stop for the method and moves E
   on (`nativeRebindNote`, `NativeBoundList.rebindAfter`); a publication of
   the method, inside its participation, before the dependencies' read,
   waits until every worker's code epoch word is past E
   (`nativeRebindWait`); the request is deferred meanwhile
   (`NativePublisherOwn.rebindDeferred`, counted `nativeRebindDeferred`),
   the workers are asked to leave native code at their next poll
   (`codeEpochWanted`), and `serviceRetired` makes it ready again. The
   compile thread checks at the facts' read too, so it lowers nothing it
   cannot publish. No load or compare is added to `nativeContinue`. With
   the fix: `republishedInside=false leftAfterStop=0 rebindDeferred=1`,
   the worker came back to an empty line and went on interpreted
   (`toInterpreterUnbound=1`), right answer, bound after it left
   (`step0/item1-fix.txt`). The broken variant `republishBeforeCodeEpoch`
   (a switch of `NativeDepTestSwitches`) publishes under the worker, which
   goes on in its old code, and the verifier's new row reports it ("was
   published again before the code epoch passed the stop that unbound
   it"). The seeded variant of the same name: 20 hits of 200, first at
   seed 1, no unbroken seed failing
   (`runs/seeded-search-republishBeforeCodeEpoch.txt`).
2. **A dependency's dependents by index.** `NativeBoundList.depIndex`
   (a dependency to the bound methods whose groups name it), written and
   cut with `deps` (`recordDeps`, `cutDeps`, `remove(at:)`); `dependents(of:)`
   reads it, so a forward (`nativeDepForward`) no longer scans every
   group. The death pass keeps walking group by group: it was tried over
   the index's keys first and was slower. The verifier has a row: the
   index agrees with the groups' dependencies. Measured by hand in a
   release build (`DepIndexMeasureTests`, `KAJO_DEP_INDEX_MEASURE=1`, in
   one host stop over a made-up side table of 3560 bound methods with four
   distinct dependencies each; `step0/item2-measure-release-2.txt`, five
   rounds): the death pass's walk 3.0 to 6.6 µs (decision 89's walk of the
   bound list itself was 9.3 µs for 3560), the same walk over the index's
   14 240 keys 15.9 to 34.4 µs (the form not kept,
   `item2-measure-release.txt` first had it at 11 µs against 2.7);
   the dependents of 1000 forwarded dependencies 10.8 to 35.5 µs by the
   index against 9.4 to 16.7 ms by part 1a's scan. Broken by hand (the
   index not cut, `step0/item2-broken-index.diff`): `DependencyTests`
   fails on the verifier's new row ("the dependencies' index names method
   8000 for dependency 7024, which its group does not name",
   `item2-broken-index.txt`).
3. **The weekly run says when it measured no device.** Why the state
   read as it did, read without driving a device: the weekly run of
   2026-12-14 kept `devicectl list devices` in its `devices.txt`, where the
   iPhone and the iPad read "available (paired)" and the script asked for
   " connected "; devicectl says "connected" only while a CoreDevice
   tunnel to the device is up, and the tier's matrix three hours later
   (`device-rows.sh`, which installs and so brings the tunnel up) measured
   the phone. `scripts/weekly.sh` now takes a physical device listed
   "connected" or "available (paired)", never a simulator
   (`weekly_devices`, and `weekly.sh --devices <list>` prints what it would
   measure); a run that was to measure devices and measured none puts
   "NO DEVICE MEASURED: ..." in its summary's first lines and fails the
   step `devices` (its last log line reads `failed=1 (devices)`);
   `KAJO_WEEKLY_DEVICE_LIST` names a list to read in place of devicectl's
   (a stand-in). `scripts/check-tier-test.sh` has the checks, with a
   stand-in list: 268 checks, ok (`step0/item3-check-tier-test-2.txt`; the
   first run failed its own check, which read the summary's first five
   lines where a dirty tree's NOTE pushes the line to the seventh). On the
   start the weekly run itself is the failing run: "devices: none
   attached" with both devices available (`~/kajo-weekly/2026-12-14/gates.log`,
   `devices.txt`) and `failed=1 (tsan)`, the devices not counted.
4. **The Delay's end test makes its own order.**
   `DelayEndTests.aDelayPendingWhenTheVMEndsDoesNotTouchIt`: a round in
   which the Delay was due before the VM ended (the end report reads no
   timer pending, or the Process was not waiting) is void and runs again
   with a Delay four times longer, at most five rounds; the assertions are
   unchanged and are the round's that ended with its Delay pending; each
   round prints `delay-end round= ms= ... void=` and the test
   `delay-end rounds= ms=`. Forced by hand with `KAJO_DELAY_END_HOLD_MS`
   (the test's thread held past the first round's Delay before the end,
   the weekly run's order): on 493e0e5 with the hold alone
   (`step0/items4-5-seam-only.diff`) the test fails as the weekly run's did
   (`end.timersPending == 1` and the late signal never came,
   `step0/item4-start.txt`); on the head round 1 is void and round 2 (8 s)
   passes (`item4-head-hold.txt`); without the hold one round
   (`item4-head.txt`).
5. **A request with no reply says where the target stood, whatever the
   request.** `ProtocolClient` (`Sources/KajoDev/Client.swift`) keeps the
   address it connected to, and a wait that runs out (`send`, and the
   quiet-bounded `send`'s quiet and ceiling) asks a process-wide hook for a
   line about that address, with the client's own lock let go, and adds
   it to the error ("; where the target stood: ..."); no hook, no line.
   The tests set the hook once (`TargetStandings` in
   `DevelopmentAnswersTests.swift`) and register each kind of target they
   start: a `RunningTarget` (the headless `DevTarget`, by its socket path)
   and the app's serving half in `AppServingTests` (by its TCP address);
   the line is part 1a's `targetStanding` (the server's counters, each
   live Process with its frames). No bound is longer. By hand
   (`KAJO_REQUEST_NO_REPLY=1`, an `evaluate` with a bound of a
   microsecond): on 493e0e5 the error is "no reply to evaluate within
   1e-06 s" alone (`step0/item5-start.txt`); on the head both kinds of
   target print the line (`item5-head.txt`).
6. **One reading: the tag test's quiet margin past its bound.**
   `LocalTools.until` (`ToolsTests.swift`) checks its quiet bound after
   every probe that did not hold: the quiet stretch at that moment against
   60 s. When a probe holds, the wait ends with success, and the margin line
   printed `max(longestQuiet, now - lastChange)`: the stretch up to the end
   of the successful probe, which no check compared (a probe can take
   seconds under the loaded sanitizer). So the weekly run's 64.4 of 60 s was
   a passing wait whose last, successful probe ended past 60 s of quiet; the
   bound is enforced at every check. Fixed in what is printed, as decision
   55's lesson asks (the line carries the expression the wait uses): on a
   success the quiet value is `longestQuiet`, the largest value the bound
   was compared with. On the head the test prints 0.042 of 60 s
   (`step0/item6-head.txt`).

Step 0's disassembly diff (`~/kajo-scratch/native-tier-core/part3/scripts/disasm-diff.sh`,
the start against 050a253, the last commit of step 0;
`disasm/step0/list.txt`): 413 checked functions, 413 the same,
`interpret` among them (1 543 lines), none unpaired. Step 0's protocol
change lives in the publisher and in stops, none of it on the hot path's
objects.

### The candidates and the code

- **Candidates** (`Sources/KajoVM/Native/NativeHot.swift`, `jitGuesses`). A
  worker that reaches a method's threshold (`jitCount`, at a budget check
  or where native code left for the method) and has inlining on reads the
  method's bytecodes (pinned for good) for its first 16 distinct plain
  send selectors, then the entries of its two lookup caches (the
  interpreter's 2048 lines of two and native code's 2048 of one, one pass
  each) whose selector is one of them; a selector whose entries all name
  one method (not the asking method itself) gives a guess, at most four. No
  allocation: a stack buffer of 32 words. The guesses travel with the
  request (`jitAsk`): one slot of the requests' weak list each, taken
  under `requestLock` with the request's own (the room check counts them),
  so a death clears one and a forward rewrites it while it waits
  (`NativeRequest.g0`...`g3`).
- **The facts' read** (`compileBatch`, inside the facts' participation):
  each guess's slot is read again and its callee's facts read from the
  running heap as a requested method's are (`liveNativeMethodInfo`); a
  cleared slot or an entry that holds no method is no callee and its slot
  goes. The facts' text (version 3, `nativeFactsText`) carries each
  method's callees as `inline`, `ilits`, `iins` and `iend` lines.
- **Eligibility** (`lower/src/lib.rs`, `inline_reason`), decided by the
  lowering, which the compile thread runs, from the callee's own facts:
  no primitive, no flags (handler, unwind, block, needsHome), a method
  and not a block, at most two arguments and no temp beyond them, at most
  16 bytes of bytecode, every instruction one the inlined body runs
  inline: the pushes (self, a literal, nil, true, false, a small
  integer, an argument, a receiver's slot), a store into an argument or
  a receiver's slot, pop, dup, forward jumps, the SmallInteger arithmetic
  and comparisons (`+ - * < > <= >= = ~=`), `== ~~ isNil notNil`, and the
  returns. Anything else (a send of any kind but those, `ext`, a closure,
  `thisContext`, super, a non-local return, a backward jump) is a reason,
  reported per guess (`inline-no: <h0> <h1> <callee> <reason>`); a guess
  whose selector and argument count match no plain send of the method is
  "no plain send of its selector". A guess that is not eligible is a
  plain send. The lowering reports each inlined callee by the group's
  hash (`inline: <h0> <h1> <callee> <sites>`).
- **The inlined send** (`F::send`, `F::inline_body`): the plain send's
  first steps as they are (the operands flushed, the poll's test, the send
  counted, the cache probed); then the method the line names is compared
  with the callee's oop, a constant of the code, and the stack is checked
  for room for the callee's frame (its header at the operands' top, its
  operands above, as an activation checks); either failing is the plain
  send, counted (`W_NINLINE_PLAIN`; a probe miss at an inlined site too).
  The body runs on values: the receiver and the arguments are the
  caller's operands, the callee's operands Cranelift variables; its blocks
  are the callee's pcs (forward jumps only). Its return tail-calls the
  caller's hot function after the send with the result on top (the cold
  function, with the result also stored in the frame, when that pc is not
  hot). Each inlined send bumps `W_NINLINE`. No poll, no call and no frame
  on the way.
- **The way out** (`F::inline_out`, `k_inline_out`, VT15
  `nativeInlineOut`): a slot guard, a store's guard (read-only, bytes, too
  few slots), the marking barrier's word, a post-store conflict (a
  relocating receiver), the young barrier's remember, an arithmetic or a
  comparison the SmallInteger form does not take, a jump on a non-Boolean.
  It writes the callee's frame as an activation writes it (its arguments
  as they are now, its five header words: the callee, the caller's pc
  after the send, the caller's fp and header, an empty context; its
  operands at the instruction's depth), then tail-calls the shared
  `k_inline_out`, which calls VT15 with the callee's registers at the
  instruction that was not taken. The VM counts the cause and continues
  the callee's frame through `nativeContinue` with the caller's frame as
  the frame native code was in: in the callee's own code when it has a
  group (its cold function at that pc), else interpreted, with the
  caller's native marker set so that the callee's return resumes the
  caller natively. The VM redoes the instruction there with its own code:
  for a store's slow half that is the whole store again through the VM's
  barriers (a store done twice with one value), where the brief had the
  plain store's void call after the frame (a deviation, below).
  **Which frame is on top when each VM call returns:** VT15 is the
  inlined body's only call into the VM, and the callee's frame is written
  before it, so the frame on top when it returns, and in every stop inside
  it, is the callee's own; `nativeContinue` reads the callee's line. Every
  other VM call of the caller's code (the plain send's slow halves, the
  polls, the caller's own stores) is the plain code's, after which the
  frame on top is the caller's or a frame the VM activated, as before
  this part.
- **Versions**: the interface version 5 (`nativeFormatVersion`; VT15 and
  the worker's words `W_NINLINE` and `W_NINLINE_PLAIN`, `Worker.inlined`,
  the worker's last field, in the layout constants, so the layout hash
  moved); the facts' version 3. The lowering's flag `LOWER_INLINE`
  (262144) is set by the compile thread only (`NativeJitConfig.inline`;
  `KAJO_JIT_INLINE=0` off, `=1` on, unset `NativeJitConfig.inlineByDefault`,
  false until the rule decides); `kajo aot` never sets it, and
  `k_inline_out` is defined only with it, so `kajo aot`'s objects keep
  their bytes. The broken variants are lowering flags the tests pass
  (`LOWER_BROKEN_INLINE_NO_FRAME`, `_WRONG_PC`, `_NO_ROOM`,
  `_NO_COMPARE`).
- **Dependencies**: a group's dependencies are the callees the lowering
  inlined into it, whichever request of the batch carried the guess (two
  methods of one content share a group); their slots stay taken until
  the batch's publications end, where `publicationDeps` reads them again
  (a cleared or rewritten slot drops the request); every other guess's
  slot goes after the lowering. The test seam's declaration is now keyed
  by a slot of the weak list too (no raw oop of a method across a stop).
  The verifier: a bound group whose report counted inlined sites and that
  has no dependency recorded is a failure (`NativeBoundList.inlineSites`).
- **Counters**: on the run line under `--jit`, `jitInline`,
  `jitInlineGuesses` (guesses read at the facts' read),
  `jitInlineSites` (sites compiled with a guess), `jitInlineGroups`,
  `jitInlineNot` (guesses not inlined, by reason), `jitInlined` (inlined
  sends run), `jitInlinePlain` (sends at an inlined site that took the
  plain way), `jitInlineOutRead`, `...Store`, `...Barriers`,
  `...Conflict`, `...Remember`, `...Arith`, `...Jump` (ways out by
  cause); groups unbound for a dependency are part 1a's
  `nativeDepUnboundDeath` and `nativeDepUnboundForward`.

### Tests

- Lowering unit tests (`lower/src/lib.rs`): an eligible callee (a
  getter) is inlined at its send and reported by its caller's hash, and
  nothing is without the flag; each kind of ineligible callee has its
  reason and no site (primitive, block, flags, arguments, temps, size,
  send, special send, closure, `thisContext`, super, non-local return,
  backward jump, ext, an argument index past the arguments); a callee of
  another selector is "no plain send of its selector"; a callee line
  outside its method, and a method that ends inside one, are refused; the
  flag's value is the VM's. `lower-test` reads 28 of 28.
- `InlineTests` (VM, the compile thread's steps driven by the test):
  a getter, a setter and a constant inlined, right answer, every send of
  the three sites but the probe's misses inlined; inlining off compiles no
  site; a site that turns polymorphic (a subclass's override) takes the
  plain way; ways out reached by holding the state: an overflowing `sq`
  (arithmetic), a jump on a non-Boolean (the error names `ICell>>pick:`,
  the callee's frame), a read-only receiver at a setter (the refusal names
  `ICell>>x:`), a young value into an old receiver (remember; a collection
  after keeps it), a store while a marking cycle is held (the barriers);
  a callee replaced by an install takes the plain way and its death at
  the next collection unbinds the caller (`nativeDepUnboundDeath` 1); a
  callee replaced while a worker is held on the way out (VT15's hook,
  the callee's frame written) and while a worker is held in a primitive
  the caller called: right answers, no inlined body of the replaced
  callee run after the stop; an older module (interface version 4)
  refused at the bind. Broken variants as lowering flags: no probe
  compare (the override's answer wrong: 5651 for 5750), the wrong caller
  pc (the callee returns to the send and sends `sq` to its result: a
  `doesNotUnderstand #sq` of a LargePositiveInteger); no frame written
  and no room check crash, by hand (`KAJO_INLINE_BROKEN=noframe|noroom`).
- The random programs under the hot JIT with inlining, with and without
  the replacing thread (`randomProgramsAgreeWithTheirModelUnderTheHotJitInlining`
  and `...ReplacingMethods`, 8 configurations, tallies of their own, the
  tally rule's rows): every answer the model's; driven past their ten
  seeds (to `KAJO_HOT_ENTRY_SEED_BOUND`, 300) until an inlined send ran
  and, with the replacing step, a group was unbound for a dependency;
  not under `preemptEveryPoll` and `stopEveryPoll`, where every send's
  poll is due and takes the plain send before the probe (no inlined body
  runs there by design); under `collectEveryAllocation` with the
  replacing step only the unbinding is driven (300 seeds ran no inlined
  send there: every allocation's stop flushes the caches the probe reads).

### Measured and checked

All under `~/kajo-scratch/inlining/v1/part1b/`.

- **The rule** (`rule/`; `read.txt`, `run1.txt`, `run2.txt`, the reader
  `read.py` and driver `run.py` stamped in `reader-time.txt` before the
  first launch): H a plain release `kajo` of the head, S of the start
  493e0e5; four arms (two inlining-off twins, on, the start) rotated
  launch by launch, nine launches each, one worker, `--jit hot`. run2
  (d8a7bca), on against off: K wall 0.990, CPU 1.009; D wall 1.000, CPU
  1.027; C1 to C3 controls (no inlined send) 1.000 to 1.027; G (a loop of
  a getter, a setter and a constant, reported) 0.583. Inlined sends a
  launch: K 13.9 million, D 1.26 million, G 13.4 million. VERDICT NO.
- **The run line on both images under `--jit hot` with inlining on**
  (`runs/ktest-inline-*.txt`): the kernel's 272 tests and the development
  image's 367 pass; guesses 541 and 659, sites compiled 203 and 232 in 92
  and 104 groups, not inlined by reason (kernel) temps 103, send 84, size
  81, primitive 67, closure 31, arguments 27, special send 16, flags 1;
  inlined sends 13.9 and 20.6 million, plain at inlined sites 558 110 and
  464 771, ways out: remember 81 304 and 78 738, arithmetic 2 each, none
  of the others; groups unbound for a dependency 0 (the tests replace no
  inlined callee).
- **`interpret` identical**: the disassembly diff of the hot path's
  objects (`disasm/final/list.txt`, start against 5075147; d8a7bca
  changes the lowering only): 413 compared, 409 the same, `interpret`
  among them (1 543 lines); 4 differ (`makeNativeInterface`,
  `nativeWrapperHookAt`: the new slot and hook kind;
  `Interpreter.init(image:)` and an outlined copy of `NativeBinding`: the
  new fields); 12 unpaired (`nativeInlineOut` and its `@objc` thunk, and
  ten specialized Array helpers the new arrays bring). After step 0: 413
  of 413 the same.
- **The three kinds of site** (`disasm/sites/getter.txt`, `setter.txt`,
  `arith.txt`, from the lowering's unit-test facts in a scratch copy): the
  probe's compare of the line's method with the callee's constant, the
  room check, then the body inline (a slot load; a store with its
  post-store check; a multiply with its overflow test) and the tail call
  of the caller's hot function.
- **A/B** (`ab-control/`, `ab-head/`, `ab-jit-control/`, `ab-jit-head/`):
  interpreted rows at 1 worker 0.998 to 1.003 except `st-closures` 0.978
  (the control 1.000); the loop at 32 mod 64 on both sides. `--jit hot`
  rows with inlining off: see above.
- **Gates by hand**: the Linux VM pieces plain and loaded (706 tests each,
  0 failed, 12 of 12 loops); the new suites under ThreadSanitizer beside
  twelve loops (35 tests, 1125 s, 12 of 12 alive); the seeded gate (403 s,
  rc 0) and every variant searched again over 200 seeds
  (`runs/seeded-search-all.txt`; `republishBeforeCodeEpoch` 20 of 200,
  the held ones as before); `lower-test` 29 of 29; the models (`cd models
  && swift test`, 38 tests in 10 suites, 81 s); the whole VM target
  before the commit (706 tests, one failure then fixed and run again).
  On d8a7bca: `scripts/check-tier-test.sh` 268 checks ok (a first run
  beside the sanitizer run's busy loops failed two checks, the weekly
  script refusing beside them, as it should); `native-late`,
  `native-memory` (golden and kernel-test) and `native-jit`'s golden all
  rc 0 (`runs/native-*.txt`).

### The first tier

On b1db0f4 (code d8a7bca) into `check/`, stopped by the agent after
`apps` with three gates failed, each the part's own: `tsan-load` (the
inlining random suite under `collectEveryAllocation` ran no inlined send
in 300 seeds under the sanitizer: every allocation's stop flushes the
caches the probe reads), `ios-check` and `apps` (seven `unsafe` markers
in `NativeHot.swift` that the swift.org toolchain on PATH accepted and
Xcode's and the iOS SDK's flag, the lesson of decision 61's
`pthread_from_mach_thread_np` again; the clean build on PATH read 0
warnings), and `soak` (the inlining suites shared the primitive helper's
tally key with the hot suites, so one took the other's count: "a helper
that is reused takes its tallies as an argument", again; the tally rule's
test does not see keyed tallies). Fixed in 575d635: the markers in the
forms `Send.swift` uses (`just ios-check` and `just apps` 0 warnings), a
key of their own, and no inlined send asked under
`collectEveryAllocation` without the replacing step. The gates that ran
before the stop passed (`check-tier-test`, `clean-build`,
`swift-test-load`, `arc-check`, `seeded`, `golden`, the four native
gates, `test-release`, `model-check`, `fuzz`). The disassembly diff on
575d635 reads as on 5075147: 413 compared, 409 the same, `interpret`
among them.

### The tier

The first tier (`check/`, above) was stopped after three failures of
the part's own, fixed in 575d635. The second, on f979e58 (code 575d635)
into `check-2/`: `failed=1` in 11 289 s, `tsan-load` on the test named
first above; every other gate passed (`check-tier-test`, `clean-build`,
`swift-test-load` 688 s, `ios-check`, `arc-check`, `seeded`, `golden`,
the four native gates, `test-release`, `model-check`, `soak`, `fuzz`,
`apps`, `kernel-test`, `jit-default`, `linux` 1727 s, `new-check`, `ab`,
`matrix-mac`, `matrix-iphone`, `lower-test`). The tier's A/B: every
interpreted row 0.965 to 1.006, instructions 0.999 to 1.004, the loop at
32 mod 64 on both sides. `env.txt` beside each holds PATH and the tools'
versions only.

## The main session's check of part 1b

2026-12-14, under `~/kajo-scratch/inlining/v1/part1b/verify/rule.txt`
(written before the agent started). Outputs in
`~/kajo-scratch/inlining/v1/part1b/verify/`. The record is
`docs/decisions/116-inlined-sends-part-1b.md`.

- **The models** (`x2-model-check.txt`): `just model-check`, 96 tests,
  rc 0.
- **The republication rule, read whole.** The unbinding stop notes the
  code epoch and moves it on (`nativeRebindNote`, for the causes
  `depDeath`, `depForward` and `test`); both publishers ask
  `nativeRebindWait` inside their participation, before the
  dependencies' read; a deferred request is made ready by
  `nativeRebindService` outside participation and then asks
  `nativeRebindWait` again, so no decision rests on a reading taken
  before a wait. While a request waits the compile thread's wait is
  timed at 100 microseconds, the form a retired range's wait has. A
  dead or forwarded method's key is cut in that stop.
- **The candidates, read whole.** The guesses are read on the asking
  worker's thread with no poll between the caches' read and the slots'
  take under `requestLock`; the compile thread reads each guess's slot
  again inside the facts' participation; the callees compiled into a
  group keep their slots until the batch's publications end and are
  read again there (`publicationDeps(compiled:)`). A batch is its own
  unit and finds groups in its own module only, so no group with
  inlined code is bound without its dependencies. A raw oop of a callee
  is kept only to compare a slot's reading with.
- **The lowering's inlined body, store and way out, read whole**
  (`F::send`, `inline_body`, `inline_return`, `inline_store`,
  `inline_out`, `k_inline_out`, and `nativeInlineOut` with
  `nativeContinue` and `markCaller`): the probe's compare is with the
  callee's oop as a constant; the room check comes before the body; the
  body holds no call; each way out writes the arguments, the five
  header words (the caller's pc the one after the send) and the
  operands at the instruction's depth before its one call; the frame on
  top inside slot 15 is the callee's. No fault found.
- **The new suites** (`x6-suites.txt`, a debug build): `InlineTests`,
  `RepublishTests`, `DependencyTests` and `DelayEndTests`, 29 tests,
  rc 0; the broken variants in the suite print what they assert
  (`republishedInside=true leftAfterStop=1` without the wait).
- **The default's rule** (`rd.py`, `x8-read-mine-run2.txt`,
  `x8-mine-K.txt`): the rule's hash is the recorded one; a reader of
  the main session's own gives A NO, B YES, C NO (the development
  tests' CPU 1.0405 against 1.0333; `st-ivars` wall 1.0196 against
  1.0150, a control row), D YES, verdict NO; eight launches on the
  kernel's tests read 3.99 to 4.02 s and 4.86 to 4.87 s of CPU with
  inlining on (the agent's 3.95 to 4.07 and 4.83 to 4.93). Three rows
  are 0.4 to 0.75 s read at 10 ms, so clause C failed on one and three
  clock steps; the rule is the main session's.
- **The hot path's disassembly** (`x7/`): the main session's own diff of 575d635
  against 493e0e5: 413 functions compared, 409 the same, `interpret`
  among them (1543 lines); the four that differ are
  `makeNativeInterface`, `nativeWrapperHookAt`,
  `Interpreter.init(image:)` and an outlined copy of `NativeBinding`;
  12 unpaired. The agent's reads the same.
- **The tier** (`check-2/`, from its files): f979e58, `failed=1`,
  every `leftover=0`, no margin THIN or PAST, the one failure as the
  agent says, with the line that names the Process ready at
  `View>>set:to:`; the counted runs were made after the tier ended.
- **Not repeated:** the Linux, sanitizer and seeded runs by hand, the
  two broken variants by hand, the object comparison.

## Part 2: special sends

Briefed 2026-12-14 by the main session while the owner was away, from a
reader's 275 facts with a file and line each
(`~/kajo-scratch/inlining/v2/facts.md`, read at fecac14; F-numbers below
are its). It follows decision 116, which built inlining for small leaf
methods and left it off: 1 percent on the test rows. This part goes
where the calls into the VM are.

### What the facts say

- A special send (`=`, `at:`, `at:put:`, `size`, `value` and the rest,
  23 opcodes, F1 and F2) has an inline form in compiled code only for
  two SmallIntegers, for `at:` on an Array, for `value` on a
  BlockClosure, and for the identity and nil tests (F6 to F28). Every
  other case calls the VM through one shared function (`k_special`,
  the interface's slot 5), and `//`, `\\`, `at:put:` and `size` call it
  always.
- In the VM that call runs the VM's own fast path (two numbers; an
  Array or a ByteArray; a closure) and otherwise makes a real send of
  the selector (F64 to F71). A real send activates the method in the
  VM and comes back into compiled code through `nativeContinue`. With
  the entry at a send on, the fallback to a bound method misses the
  interpreter's cache on every send (F74, F75).
- Decision 93 counted these calls with every method compiled, on the
  kernel's 268 tests (F114): of 79.3 million calls into the VM, `=` on
  an object 14.9 million (nearly all a send of `Symbol>>=`, which is
  `^ self == anObject`), `size` 11.8 million (9.5 answered by the VM's
  fast path, 2.3 a send of `OrderedCollection>>size`), `at:put:` 11.3
  million (11.2 the fast path), `class` 3.3 million, `=` on an
  immediate 1.1 million, `at:` 0.9 million sends, `value` on what is no
  closure 0.8 million, `//` and `\\` 0.7 million. Those tables are of a
  module bound at start, not of the hot JIT, and no counter by special
  selector exists in the tree (F103, F120).
- Part 1b's machinery does not reach a special send: guesses are taken
  from `send` instructions only (F121, F125), sites are plain sends
  only (F130, F131), generated code has no special selector's oop
  (F139), and no shared function a special send reaches holds a cache
  probe (F38). Native code's lookup cache does hold a special send's
  line under the selector's own Symbol (F124).
- The lowering knows five class indexes (SmallInteger, SmallFloat,
  Character, Array, BlockClosure) and has no byte load or store (F47,
  F54).

### Step 0

1. **Counters, first.** VT_SPECIAL's and VT_EXEC's calls counted by
   special selector (or opcode) and by outcome (go on, a function, nil),
   and the primitive helper's calls by primitive number, in slow paths
   only, behind a pointer the worker already has (no field of `Worker`,
   `VMConfig` or `VMState` moves), on the run line and in `kajo test`'s
   native event under `--jit`. One launch of the kernel's 268 tests and
   one of the development image's whole test run under `--jit hot`, read
   before step 1 and again after each step: the tables are this part's
   before and after.
2. **The no-reply failure.** F154 to F167: in the failed test nothing
   but blocks on the main dispatch queue runs a main turn, the test's
   client waits off the main thread, and other tests marked for the
   main actor in the same shard hold the main thread for long (one took
   1022 s under the loaded sanitizer, three wait untimed on the main
   thread). First force it: a sibling test of the main actor that holds
   the main thread 70 s makes the serving test fail with the line it
   printed in the tier. Then fix it where the facts point: the tests
   that take the main thread run one at a time (one serialized parent
   suite, the lesson "tests that take a resource of the whole process
   are one serialized suite"), or the fix the forcing run shows to be
   right if it is another. The forcing test passes after, 3 of 3.
3. **The 8 to 10 MB.** One reading, bounded at half a day: a launch
   with inlining on and one with it off each print, at their end, the
   process's footprint, the allocator's bytes in use and the code
   region's bytes touched in each half; say where the difference is or
   what was ruled out. F205: the data half's high-water mark is 64 KiB a
   batch. No system tool that can prompt (`vmmap`, `footprint`, `sample`,
   a debugger).
4. **Decision 116's sentence** on the share of inlined sends is
   corrected by the main session with this brief (18 percent, not 22:
   inlined sends are not among `nativeSends`, F105).

### Step 1: more inline forms

Each behind one lowering flag (`LOWER_SPECIAL_FORMS`), set by the
compile thread only; `kajo aot` never sets it. Each form takes exactly
the cases the VM's own fast path takes (F68 to F70), checks one by one
before any arithmetic, and leaves through `k_special` as today for
everything else, so the VM still decides every case the form does not
take. Each form counts its answers in a word of the worker.

- **`size`** on an Array: the header's count field (as `at:` reads it).
  On a ByteArray if a class index for it joins the constants: the count
  field unless it is the long-bytes sentinel (F48, F68).
- **`at:put:`** on an Array: the receiver an object of exactly Array's
  class, not read-only, the index a SmallInteger from 1 to the count;
  then the store as `F::store` makes one (the barrier word's test, the
  seq_cst store through the entry's state word, the post-store check,
  the young barrier), with each slow half a call of `k_special`, where
  the VM runs the whole `at:put:` again with its own barriers (part
  1b's way: a store done twice with one value). The answer is the
  value. No byte store in this part.
- **`//` and `\\`** on two SmallIntegers: floor division and its
  remainder; a zero divisor and the one overflow (`minVal // -1`) go to
  `k_special`.
- **`class`**: only if the class object is two loads from words the
  worker already holds and no stop can move what the second load reads;
  otherwise it stays with `k_exec` and the doc says why.

### Step 2: a special send that is a send

Behind a second flag (`LOWER_SPECIAL_SENDS`), compile thread only.
Where a special send's inline form does not apply and the receiver is
of a class the VM's fast path does not take for that selector, the
code makes the send itself: the plain send's code (`F::send`) with the
special selector's Symbol as its selector, the opcode's argument count
and the opcode's own length for its poll. So: the poll's test, the
send counted, native code's cache probed, a hit tail-calls the callee's
native activation, and a miss or an unbound callee goes the plain
send's slow way (`k_send_rest`). No call of VT_SPECIAL on that path.

- **Which receivers.** Arithmetic and comparisons (`+` to `>=`, `=`,
  `~=`, `/`, `//`, `\\`): every receiver that is not a SmallInteger, a
  SmallFloat, a Float or a LargeInteger; those stay with `k_special`.
  `at:`, `at:put:`, `size`: every receiver that is not exactly an Array
  or a ByteArray. `value`, `value:`, `value:value:`: every receiver
  that is not a BlockClosure. The class indexes this needs join the
  layout constants, and the special selectors' oops join the facts'
  text.
- **Guesses and inlining.** `jitGuesses` also collects the selector of
  each special-send opcode the method holds, and a special site takes
  an eligible guessed callee as a plain site does (part 1b's body, way
  out and dependencies, unchanged). `Symbol>>=`, `Character>>=`,
  `Object>>=`, `OrderedCollection>>size` and a getter named `value` are
  eligible as they are.
- **The table this step owes before its code:** every slow path a
  plain send can take (`k_poll_send`, `k_send_rest` and what
  `nativeSendSlow` does with a primitive, an unbound callee, a lookup
  that fails, a stepped Process, a stop), and for each what it assumes
  about the instruction (its length, its literal, its pc after) and
  what the interpreter does when it runs the special send again from
  that pc. A row that does not hold for a special opcode is fixed or
  the case stays with `k_special`.
- No protocol changes: no new way back into compiled code, no new
  state of a group. `just model-check` stays as it is, and the doc
  says so with the table above as its reason.

### Versions and switches

The interface version becomes 6 and the facts' version 4 (new
constants, the special selectors' oops; every older module is refused).
`KAJO_JIT_SPECIAL_FORMS` and `KAJO_JIT_SPECIAL_SENDS` (0 or 1) beside
`KAJO_JIT_INLINE`, each with a constant for its default, false until
the rule decides. A send made by step 2 counts in a word of its own.

### Tests, before the code, with broken variants

- **Forms.** For each form a sweep against the interpreter's answer
  over the edge values (an index of 0, the count, the count plus one,
  minVal, maxVal, a non-integer; a read-only receiver; an Array of
  another class's subclass; a ByteArray at the sentinel; negative
  operands, a zero divisor and `minVal // -1`), and the store's slow
  halves reached by holding the state (a young value into an old Array,
  a store while a marking cycle is held, a relocating receiver). Broken
  variants as lowering flags: no bounds check, no read-only check, no
  post-store check, a truncating division; each fails a named check or
  is by hand with its trap message recorded.
- **Sends.** `=` on Symbols, Characters, Strings and an object of a
  class that defines `=`; `size`, `at:` and `at:put:` on an
  OrderedCollection; `value` on what is no closure; a selector the
  receiver does not understand; an override installed after the code
  was compiled (the plain way, then the caller unbound at the callee's
  death); a stepped Process; a callee replaced while a worker is held
  inside. Each asserts the answer and, by the new counters, the path
  taken. Broken variants: the wrong selector's oop, the wrong argument
  count, a number receiver sent instead of left to the VM.
- **The random programs** get steps that make special sends on
  receivers that are not numbers and `at:put:` and `size` on Arrays, from
  a stream of their own, under the hot JIT with each switch on, in the
  configurations part 1b's suites run; the tallies are their own and
  have rows in the tally rule.
- The lowering's unit tests for each form and for a special site.

### Bar

- `interpret` identical instruction for instruction; the disassembly
  diff of the hot path's objects on the final code commit.
- With the three switches off, no interpreted and no `--jit hot` row of
  the A/B slower past the start's own spread.
- `kajo aot`'s objects the start's but for the version, the layout hash
  and the method hashes (said with the bytes that differ);
  `scripts/native-sends.txt` and `native-cc`'s ceiling unchanged.
- An older module (interface version 5) refused at the bind.
- The core tier `failed=0`; `lower-test`; before the tier, by hand: the
  Linux VM pieces, the new suites under the loaded sanitizer and in a
  release build, `just ios-check` and `just apps` (every new `unsafe`
  expression), `native-late` and `native-memory`.
- The counters' tables before and after each step, on both rows.

### The default

Decided by `~/kajo-scratch/inlining/v2/rule.txt`, written before the
agent starts: arms under `--jit hot` with the switches off (twice),
forms on, forms and sends on, all three on, and the start's binary; the
kernel's 268 tests and the development image's whole test run as the
rows that can show a gain, the three Smalltalk kernels as cost rows, a
micro kernel of special sends reported; every time read from the
launcher's own clock and the child's resource usage, not at 10 ms. The
agent runs it as written and turns on what it says, in one commit.

### Choices this brief builds as recommended

The owner may reverse each.

1. Special sends before a wider leaf inliner (decision 116).
2. Compile thread only: the product's Release module does not change
   in this part; it is decided with device rows in a later one.
3. The VM's fast path keeps every case it takes today; compiled code
   makes a send only where the VM would.
4. One part, three steps, one agent.

### Not in this part

`pushClosure`, `pushNewArray` and the non-local return (13 million calls
into the VM in decision 93's table); the primitive helper's calls (they
are counted here); byte objects' `at:` and `at:put:`; callees with
temps, sends or more than 16 bytes; the Release module; a device.

## Part 2 as built

### What is not met, said first

- **The special sends stay off by default.** The rule
  (`~/kajo-scratch/inlining/v2/rule.txt`, sha256 8d1a692d...dd72, not
  changed) names F, the forms alone: FS and FSI fail P3 on `st-sends`
  (C1), a row where they make no special send, at 1.083 and 1.088 of the
  start's CPU (bound 1.021), and P2 there too (a control row, failing
  nothing). With the special sends on, `st-sends` runs 8 to 12 percent
  slower although none is made; cause not established (the sends' tests in
  every special send's slow block, a code shape, read nowhere in the
  disassembly of that kernel yet).
- **The rule ran three times.** Run 1 (63a7ef5's code, 15b99ae) and run 2
  (dad621c) found the part's everything-off arms slower than the start
  (st-closures 1.116 and 1.195 of the start's CPU, K 1.032 and 1.017): the
  step 0 tally in the wrappers, first a count on every call (about 3 ns a
  call into the VM), then a test of its pointer that cost st-closures 31
  percent more cycles at equal instructions in the plain release build
  (59.6 million `\\` calls through VT_SPECIAL with the forms off). Both
  fixed (dad621c, b9b14a4: the tally by hand only, `KAJO_JIT_TALLY=1`, in
  counted wrappers the interface table holds only then); run 3 is on the
  final code and decides. All three name F. The reader, the launcher and
  the rule did not change between them; M's loop count changed once, after
  the tries and before run 1 (`rule/reader-time.txt`).
- **Commits are not one a form and one a send step**: the three forms are
  one commit, the send and its guesses another (the version change shared).
- **Not reached by a test**: the post-store check's half of the `at:put:`
  form (a relocating receiver; the brief's list), a stepped Process at a
  special send, a callee replaced while a worker is held inside at a
  special site. The no-bounds variant of the form is by hand.
- **The tally counts VT_SEND_SLOW's primitives only when the send gave a
  method** (`nativeSendSlowCounted`; a lookup inside the VM is not counted),
  where step 0's first form counted them all; the step 0 tables are of the
  first form.
- **The 8 to 10 MB**: about half of K's (4.8 MB) is not split by the counters
  read.

Built 2026-12-14 by part 2's build agent, from 37e6cb3. The prompt is
`~/kajo-scratch/inlining/v2/part2/prompt.md`; every raw file named below
is under `~/kajo-scratch/inlining/v2/part2/`. Toolchain: swift.org 6.4.2
first on PATH.

### Step 0

1. **The calls into the VM, counted** (a97584e). VT_SPECIAL's calls
   (`nativeSpecial`, `k_block_fallback`'s too) by the special selector's
   index and by the receiver (an object or an immediate), VT_EXEC's by the
   instruction's first byte and the primitive helper's (VT_PRIM and
   VT_SEND_SLOW's primitive methods) by the primitive's number, each with
   its outcome (go on, a function, nil), counted in the wrappers only into
   a tally behind `Worker.jit` (`NativeJitWorker.slow`, `NativeSlowTally`;
   no field of `Worker`, `VMConfig` or `VMState` moved), and printed under
   `--jit` as `jitSlowSpecial`, `jitSlowExec` and `jitSlowPrim` on the run
   line and in `kajo test`'s native event (each entry
   `<mnemonic>[.obj|.imm]:calls/goOn/fn/nil`). The tables before step 1,
   a release `kajo` of a97584e under `--jit hot` with the part's switches
   off (`step0/before-K.txt`, `before-T.txt`, `tables-before.md`, read by
   `step0/table.py`):

   | VT_SPECIAL | K (the kernel's 268 tests) | T (the development image's 367 tests) |
   |---|---:|---:|
   | all | 39 196 617 | 54 805 451 |
   | `=` on an object | 14 634 555 (14 562 696 a function) | 20 710 731 |
   | `size` on an object | 11 042 380 (8 887 780 go on) | 15 605 456 |
   | `at:put:` on an object | 9 610 653 (9 516 349 go on) | 12 199 381 |
   | `=` on an immediate | 1 129 348 | 2 221 703 |
   | `at:` on an object | 890 704 | 1 383 719 |
   | `value` on an object | 669 954 | 1 046 978 |
   | `//` on SmallIntegers | 531 788 (all go on) | 834 199 |
   | `value:`, `value:value:` | 372 517, 302 277 | 487 459, 238 466 |

   VT_EXEC on K: 11 981 433 (`pushClosure` 6 869 282, `class` 3 022 774,
   `pushNewArray` 1 214 916, the non-local return 872 831); the primitive
   helper on K: 19 788 799 (primitive 132 5 956 193, 117 4 594 696, 136
   1 284 386, 3 1 139 570, 124 1 116 641). The sends to `=` on objects are
   almost all "a function" (a real send that activated a method); `size`
   and `at:put:` mostly "go on" (the VM's fast path on an Array).
2. **The serving test's no-reply** (37248d1). The forcing seam
   (`KAJO_MAIN_HOLD_S=<s>`, by hand; `MainThreadSuites.swift`): the serving
   test marks the start of its `evaluate` and `MainThreadHoldTests` holds
   the main thread for `s` seconds from then. On 37e6cb3 with the seam alone
   (`step0/item2-seam.diff`, the tree `step0/start-seam/`), `KAJO_MAIN_HOLD_S=70
   swift test --filter 'AppServingTests|MainThreadHoldTests'` fails as the
   tier did, with the same line: no reply to `evaluate` within 60 s, the
   request's Process ready at `View>>set:to:` (`step0/item2-start.txt`). The
   fix, as the facts point: the suites whose tests take the main thread
   (`AppServingTests`, `AppJitTests`, `JitSetupTests`, `ShellEngineTests`,
   `TypingIdleTests`, and the seam's own test) are nested in one serialized
   parent suite, `MainThreadSuites`, so they run one at a time; the forcing
   run then passes 3 of 3 (`step0/item2-head-1.txt` to `-3.txt`; in each the
   serving test ran first and the hold after it). `DevelopmentAnswersTests`
   runs in the later `tools` phase, a process of its own, and is not nested.
3. **The 8 to 10 MB** (e5a1edc). The code region's stats gained each half's
   resident bytes (`mincore` up to the high-water mark) and `kajo test`
   prints with `KAJO_MEMORY_LINE=1` a memory line at its end (the footprint
   now and at its peak, the resident size, the allocator's bytes in use and
   allocated over every zone, the region's marks and resident bytes; no
   system tool). Three launches each of inlining off and on, part 1b's
   inlining on a97584e's build (`step0/mem-lines.txt`, medians in
   `step0/mem-read.txt`): the footprint is 9.0 MB larger on K and 9.5 MB on
   T, the peak the same. Ruled out: the code region (its resident bytes
   +0.2 MB in both rows, its marks within a block or three) and the live
   allocation at the end (`mallocInUse` equal to a kilobyte). Where it is:
   the allocator's zones hold 4.2 MB more on K and 8.4 MB more on T after
   the run (`mallocAllocated`, freed memory kept by the zones), so the
   difference is allocation made and freed during the run; on T that is
   nearly all of it, on K about half, and the rest of K's (about 4.8 MB) is
   not split by these counters.
4. Decision 116's sentence was corrected by the main session with the
   brief (37e6cb3).

Step 0's disassembly diff (`disasm/step0/list.txt`, the start against
37248d1): 425 functions compared, 418 the same, `interpret` among them
(1 543 lines), none unpaired; 7 differ: the counted wrappers
`nativeExec`, `nativeSpecial`, `nativeSendSlow`, `nativePrimitive` and
`nativePrimitiveSend`, and `Interpreter.destroy()` and an outlined copy
of `NativeBinding` (the tally freed with the worker's JIT state).

### Step 1: the forms

93f405a, one commit for the three forms (the brief asked one a form: a
deviation, the version change shared by all three). Behind
`LOWER_SPECIAL_FORMS` (1 << 23), set by the compile thread only
(`NativeJitConfig.specialForms`, `KAJO_JIT_SPECIAL_FORMS=0|1`, the default
`specialFormsByDefault` false until the rule decides). Each form counts
its answers in a word of the worker's last field (`Worker.special`,
`NativeSpecialWords`: `W_NFORM_SIZE`, `W_NFORM_DIVMOD`, `W_NFORM_ATPUT`),
on the run line as `jitFormSize`, `jitFormDivMod`, `jitFormAtPut`. Every
case a form does not take goes to `k_special` as before.

- **`size`** mirrors `specialFastPath`'s `case SpecialIndex.size`
  (`Special.swift`): the receiver an object (`rcv & objectTagMask == 0`),
  its header's class index exactly Array, or exactly ByteArray with a
  count field below `Header.longBytesFrom` (the long-bytes sentinel, which
  the VM sends); the answer the count field, tagged. Checks in order: not
  tagged, the class and the sentinel.
- **`//` and `\\`** mirror the arithmetic arm and `Machine.integerArith`'s
  `.intDiv` and `.mod` (`Numbers.swift`): both operands SmallIntegers (one
  test), the divisor not 0, for `//` not minVal // -1 (the one result that
  is a LargeInteger), then `sdiv`, the remainder `x - q * y`, and `q - 1`,
  `r + y` when the remainder is not 0 and its sign is not the divisor's.
  A zero divisor and minVal // -1 go to `k_special`.
- **`at:put:`** mirrors `case SpecialIndex.atPut` for an Array: the
  receiver an object of exactly Array's class index, not read-only (the VM
  sends), the index a SmallInteger from 1 to the count field, unsigned
  after `- 1`; then the store as `F::store` makes one: the barrier word's
  test first (before any store, so the marking barrier sees the old value),
  the seq_cst store through the entry's state word, the post-store check
  (the relocating bit, the state word read again), the young barrier (the
  holder's header read again). Every slow half is `k_special`, where the VM
  runs the whole `at:put:` again through `storeWithBarrier` (a store done
  twice with one value, part 1b's way). The answer is the value. No byte
  store: a ByteArray's `at:put:` stays with the VM.
- **`class`** stays with `k_exec`. The class object is three dependent
  loads, not two (the collector's state pointer `om.gc`, the class table's
  buffer `classTable`, the entry), and the table is a Swift `RawArray` that
  `registerClass` grows with `append`, outside the layout constants; the
  brief's condition does not hold.
- **Versions**: interface version 6 (`nativeFormatVersion`; `CLS_BYTEARRAY`,
  `CLS_FLOAT`, `CLS_LARGEPOSITIVEINTEGER`, `CLS_LARGENEGATIVEINTEGER`,
  `HDR_LONG_BYTES_FROM` and the four words of `Worker.special` in the
  layout constants); facts version 4 (the special selectors' oops as
  `SPECIAL_SEL_<index>`, the image's table, not layout; 0 in `kajo aot`'s
  facts, which never set the flags that read them).
- **Tests** (`SpecialFormsTests`, 12): `//` and `\\` over 12 dividends and
  11 divisors and a nil divisor, compiled against interpreted, 266 cases
  equal, 239 answered inline and 27 left (the zero divisors, minVal // -1,
  nil); `size` on Arrays of 0, 3 and 1000 slots, a ByteArray, an object
  that is no Array, a SmallInteger and nil, equal, 4 inline and 3 left; a
  ByteArray of `longBytesFrom` bytes left to the VM and answered its
  length; `at:put:` at 0, 1, the count, the count plus one, minVal, maxVal
  and nil, into a read-only Array, an object that is no Array and a
  ByteArray, answers and contents equal, 2 inline; a young value into an
  old Array (the young barrier leaves, the VM stores and remembers, a
  collection keeps the value); a store while a marking cycle is held (the
  barrier word leaves before the store); the forms off (no form answer,
  every case a VT_SPECIAL call); an older module (interface version 5)
  refused at the bind; the flags' values. Broken variants: a truncating
  division answers -3 for -7 // 2 (in the suite); no read-only check writes
  a read-only Array (in the suite); no bounds check (by hand,
  `KAJO_SPECIAL_FORMS_BROKEN=nobounds`, `step1/broken-nobounds.txt`) writes
  past the Array and the heap verifier at the end reports "entry 1794: the
  young body's back reference or size disagrees". Run on the step's commit
  (`step1/forms-tests-1.txt`, `suites-1.txt`: 125 tests of 11 native suites
  and the 8 of the nested main-thread suites, rc 0). The relocating
  receiver (the post-store check's half) is not reached by a test in this
  step.
- **The counters after step 1** (`step1/after-forms-K.txt`, `-T.txt`,
  `tables-after-forms.md`; the forms on): VT_SPECIAL on K 21 682 288
  (39 196 617 before), `size` 2 114 397 (11 042 380; the rest a real send
  of a size method, `OrderedCollection>>size` among them), `at:put:`
  1 372 105 (9 610 653), `//` none (531 788); the forms answered `size`
  8 855 328 times, `//` and `\\` 512 778, `at:put:` 8 381 940. On T
  31 174 158 (54 805 451). `=` on objects is unchanged (14.7 million on K):
  it is step 2's.

### Step 2: the send's slow paths, before the code

The plain send's code (`F::send`) reaches the VM on these paths; each row
says what the path assumes about the instruction, and what happens when
the instruction is a special send made by native code (one byte, no
literal: the selector is the facts' `SPECIAL_SEL_<index>`, the argument
count the opcode's, the pc after it `next`, a resume point of every
special opcode but `==`, `~~`, `class`, `isNil`, `notNil`, which never
send).

| path | what it assumes | a special send |
|---|---|---|
| the poll due: `k_poll_send`, VT_POLL_SEND (`nativePollSend`) | `pc` the pc after the send, `len` the instruction's length: a preemption, a step, a code epoch wanted or an unbinding rewinds `pc - len` and the interpreter runs the instruction again, polled | `len` 1 rewinds onto the special opcode, which the interpreter runs as it always does: its fast path, else a real send of the same selector (`specialSend`). Holds. |
| a cache miss: `k_send_rest`, VT_LOOKUP (`lookupForNative`) | the selector is a Symbol oop; the line is filled under (class, selector) | the special selector's own Symbol, the line the VM's fallback fills too (F124). Holds. |
| a method with no native code: VT_SEND_SLOW (`nativeSendSlow`), `invoke` | `pc` after the send, `length`, `argc` the receiver's depth: the callee's frame's caller pc is `pc` | the interpreter's fallback invokes with length 1 and the same argc (`send(..., specialSelectors[index], argc, 1, poll: true)`). Holds. |
| a primitive method: VT_SEND_SLOW to `nativePrimitiveSend` | "go on" answers at the send's resume point (`k_send_rest` reads it from `c >> 32`) | `next` is a resume point (above); a failed primitive runs the method's bytecodes with length 1 as the fallback does. Holds. |
| nothing understands it: VT_SEND_SLOW to `doesNotUnderstand` with `sel`, `argc`, `length` | the message is (selector, arguments) | the same message the interpreter's fallback sends. Holds. |
| a stepped Process | native code does not run while it steps (rule 11); a step begun at a poll rewinds as above | as above. Holds. |
| a stop inside any of them | the registers saved are the send's (pc after it, operands on the stack) and are never resumed as such; `nativeContinue` answers | as for a plain send. Holds. |
| the native activation (a hit) | the callee's frame takes `ri << 32 \| next << 8 \| length` and returns through the resume table at `next` | `next` has a resume index; where it has none (no traced depth after the instruction) the special send is not made and the case stays with `k_special`. |

So no row fails for a special opcode; the conditions the code keeps are
"not extended", "a resume index at `next`" and "a selector oop in the
facts". Nothing changes the protocol (no new way back into compiled code,
no new state of a group), so `just model-check` stays as it is.

### Step 2: the special send as a send, as built

71a4456 (the brief asked the send without guesses first and the guesses
and inlining after, each a commit; they are one, a deviation) and
15b99ae (the random programs). Behind `LOWER_SPECIAL_SENDS` (1 << 24),
set by the compile thread only (`NativeJitConfig.specialSends`,
`KAJO_JIT_SPECIAL_SENDS=0|1`, the default `specialSendsByDefault`).

- **Which receivers leave for `k_special`** (`F::special_slow`,
  `special_kind`): the special send's slow block (every inline form's,
  the float path's, and the opcodes with no form) tests the receiver as
  `specialFastPath` does for the selector and goes to `k_special` when the
  VM's fast path takes it: for the arithmetic and the comparisons (`+` to
  `>=`, `=`, `/`, `//`, `\\`, `~=`) a SmallInteger (bit 0), a SmallFloat
  (`& 3 == 2`) or an object whose class index is Float or either
  LargeInteger (`numeric`, `Special.swift`); for `at:`, `at:put:`, `size`
  an object of exactly Array's or ByteArray's class index; for `value`,
  `value:`, `value:value:` an object of BlockClosure's. Every other
  receiver (any other object, a Character, any other immediate) is sent
  the selector here. `==`, `~~`, `class`, `isNil` and `notNil` never send.
  The code wins where the brief and it could differ, and they do not: the
  brief's list is the fast path's list.
- **The send** (`F::special_send`, `F::send_sel`): the plain send's code
  with an instruction of its own (the opcode's pc and length, `b` the
  opcode's argument count) and the facts' `SPECIAL_SEL_<index>` as the
  selector: the operands flushed, the poll's test (`k_poll_send` with
  length 1), `W_SENDS`, native code's cache probed with the special
  selector's Symbol, a hit tail-calls the callee's native activation and a
  miss or an unbound callee is `k_send_rest` (VT_LOOKUP, VT_SEND_SLOW).
  `W_NSPECIAL_SENDS` counts each, on the run line as `jitSpecialSendsMade`.
  Not made (the case stays with `k_special`) for an extended instruction,
  with no selector in the facts (0, as in `kajo aot`'s facts) or with no
  resume index at the pc after it (the table above).
- **Guesses and sites at special opcodes**: `jitGuesses` also collects the
  selector of each special send the method holds (the worker's own copy of
  the image's table, `InterpreterState.specialSelectors`) when the special
  sends and inlining are both on (`NativeJitWorker.specialGuessOn`), in the
  same 16 selectors and 4 guesses as plain sends; `Plan::new` makes a
  special opcode a site (keyed by its pc, the facts' selector, the opcode's
  argument count) under the same rule (`inline_reason`), and the site runs
  part 1b's body, way out and dependencies unchanged.
- **No protocol change**: no new way back into compiled code, no new state
  of a group; `just model-check` unchanged and passing (96 tests,
  `gates/model-check.txt`).
- **Tests**: `SpecialSendsTests` (6): 17 cases (`=` on Symbols, on
  Characters, on Strings, on an object of a class that defines `=`, on a
  SmallInteger with a Symbol; `size`, `at:` and `at:put:` on a collection
  that is no Array and on nil; `value` on an object and on a SmallInteger;
  `value:` that is not understood; `+` on an object and on maxVal),
  compiled against interpreted, equal, 14 sent natively and the 3 the VM
  takes left to it; the sends off (none sent natively, every case a
  VT_SPECIAL call); with inlining, `Object>>=` guessed for a loop's special
  `=` on Symbols runs inline (999 of 1000), and after the callee is
  replaced the sends take the plain way and its death unbinds the loop
  (`nativeDepUnboundDeath` 1). Broken variants: the next index's selector
  (`=` sent as `==`: `doesNotUnderstand #==` where the interpreter answers
  true; in the suite), a SmallInteger receiver sent (`maxVal + 1` sent
  natively, `jitSpecialSendsMade` 1 where it is 0; in the suite), one
  argument fewer (by hand, `KAJO_SPECIAL_SENDS_BROKEN=argc`,
  `step2/broken-argc.txt`: `=` on an object whose class answers 77 answers
  false, the receiver read from the argument's slot). The lowering's unit
  test `a_special_site_takes_an_eligible_callee` (and the three variants
  lower). Not built: a test of a stepped Process (native code does not run
  while a Process steps, rule 11, and the table's row rests on that) and
  of a callee replaced while a worker is held inside (part 1b's mechanism,
  unchanged).
- **The random programs** (`randomProgramsAgreeWithTheirModelUnderTheHotJitSpecialSends`,
  8 configurations, 15b99ae): the hot JIT with the forms, the special
  sends and inlining on; the programs gain special steps from a stream of
  their own (`KAJO_RANDOM_SPECIALS`, 15 percent a step: `size` and
  `at:put:` on the task's Array, `=` and `value` on it, to `Object>>=` and
  `Object>>value`, which those programs alone define), in this suite's
  programs only; tallies of their own with rows in the tally rule; driven
  past ten seeds (to 300) until a form answered and a special send was made
  natively, but where every poll is due and where every allocation
  collects. First run (`step2/random-special-1.txt`): every configuration
  10 seeds, every answer the model's, forms 100 to 272 and special sends
  37 to 115 a configuration.

### The counters after step 2

`step2/after-{off,F,FS,FSI}-{K,T}.txt` and `tables-after-*.md` (71a4456's
release `kajo`, the tally on, one launch each):

| arm | VT_SPECIAL K | VT_SPECIAL T | all slow calls K | forms answered K | special sends made K | inlined K |
|---|---:|---:|---:|---:|---:|---:|
| off | 39 364 740 | 54 982 309 | 60 229 563 | 0 | 0 | 0 |
| F | 21 748 870 | 31 121 446 | 42 429 891 | 17 692 773 | 0 | 0 |
| FS | 2 057 646 | 2 425 870 | 23 628 492 | 17 438 814 | 19 448 827 | 0 |
| FSI | 1 964 284 | 2 231 595 | 23 337 780 | 17 087 524 | 19 514 001 | 28 699 071 |

With FS what is left of VT_SPECIAL on K is `at:put:` 1 271 540 (all "go on":
the form's slow halves and ByteArrays) and the `value`s on closures whose
block method has no code (786 000, all nil). VT_EXEC (12.1 million) and the
primitive helper (19.4 million) are as before: `pushClosure`, `class`,
`pushNewArray`, the non-local return, primitives 132 and 117 first.

### The default: the rule

`rule/` holds the launcher (`run.py`), the reader (`read.py`), the micro
kernel (`m/`), the images' script, their hashes and time
(`reader-time.txt`, before the first launch), the binaries' hashes, the
reference and tries (`ref.txt`), and the three blocks (`run1.txt`,
`run2.txt`, `run3.txt`) with their readings (`read.txt`, `read2.txt`,
`read3.txt`). H a plain release `kajo` of the head with its lowering; S
the same of 37e6cb3 (built in `step0/start-seam/`, whose sources are the
start's). The clock: the launcher's monotonic clock around the child, the
child's user plus system time from `os.wait4`, its `ru_maxrss` as the
footprint. Nine launches an arm a row, the six arms rotated.

Run 3 (b9b14a4, 20:04 to 20:22), each candidate against the twins (X/off)
and the start:

| row | q | bound | F/off | FS/off | FSI/off | F/start | FS/start | FSI/start | off/start |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| K | wall | 0.015 | 0.961 | 0.897 | 0.873 | 0.961 | 0.898 | 0.874 | 1.000 |
| K | CPU | 0.015 | 0.981 | 0.972 | 0.973 | 0.988 | 0.979 | 0.980 | 1.007 |
| T | wall | 0.015 | 0.975 | 0.947 | 0.930 | 0.976 | 0.948 | 0.931 | 1.001 |
| T | CPU | 0.015 | 0.971 | 0.957 | 0.938 | 0.984 | 0.970 | 0.951 | 1.014 |
| C1 st-sends | CPU | 0.021 | 1.034 | 1.117 | 1.122 | 1.003 | 1.083 | 1.088 | 0.970 |
| C2 st-ivars | CPU | 0.026 | 1.004 | 1.009 | 1.009 | 1.003 | 1.008 | 1.008 | 0.999 |
| C3 st-closures | CPU | 0.016 | 0.523 | 0.529 | 0.529 | 0.522 | 0.528 | 0.528 | 0.998 |
| M (reported) | CPU | 0.015 | 0.619 | 0.293 | 0.234 | 0.586 | 0.277 | 0.221 | 0.946 |

- F: P1 YES (K CPU 0.981 under 0.985, T 0.971 under 0.985); P2 YES (C1
  1.034 above its bound, a control row: no form answered there); P3 YES;
  P4 YES (17.6 and 23.7 million form answers); P5 YES (1.002, 1.007); P6
  YES. Passes.
- FS: P1 YES; P2 YES (C1 1.117, control); P3 NO (C1 1.083 against 1.021,
  CPU, and 1.071 wall); P4, P5 (1.021, 1.020), P6 YES.
- FSI: P1 YES; P2 YES (C1 control); P3 NO (C1 1.088); P4, P5 (1.059,
  1.042), P6 YES.
- No clause was near (none read by less than the row's twin). No row's
  bound came from an outlier (range/2 at most 0.026 in run 3), so every
  cost clause could have read NO. Off against the start: every row inside
  its bound (K CPU 1.007, T CPU 1.014 against 1.015).
- The default the rule names: F. `NativeJitConfig.specialFormsByDefault`
  is true (4310a70), the special sends and inlining stay off; a test
  asserts each default, and the gate `jit-default` fails unless both
  summaries' native events say the forms were on and answered
  (`gates/jitdefault/out.txt`; a planted off fails it,
  `planted-off.txt`).
- Run 1 and run 2 named F too; their off-against-start rows were above the
  bound (above), which the two fixes removed. C3 is a row where the forms
  halve the time (`\\` 59.6 million times).

### Measured and checked

- **The disassembly diff** (`disasm/step0`, `step1`, `final`; the start's
  sources against each): 425 functions compared, `interpret` the same in
  each (1 543 lines). After step 0, 7 differ (the five counted wrappers
  then, `Interpreter.destroy()`, an outlined copy of `NativeBinding`);
  after step 1, 8 (and `Interpreter.init(image:)`: the worker's new last
  field); on dad621c (`disasm/final`), before the counted wrappers moved
  out, 8. On the final code (`disasm/head`, ba1e353's tree): 424 compared,
  421 the same, `interpret` and the plain wrappers `nativeSpecial`,
  `nativeExec`, `nativeSendSlow`, `nativePrimitive` among them; 3 differ
  (`Interpreter.init(image:)`, `Interpreter.destroy()`, an outlined copy of
  `NativeBinding`: the worker's new last field and the JIT state's tally);
  10 unpaired (the four counted wrappers and their `@objc` thunks, and
  `makeNativeInterface` with its new argument).
- **`kajo aot`'s objects** (`runs/aot-cmp.txt`, `aot-cmp-v5.txt`): H's and
  S's objects of the kernel image differ in 3.7, 12.4 and 12.1 million bytes
  in the three configurations (the method hashes cover the interface
  version) with code of equal length; built again with the start's
  interface version in the hash (a scratch build, never committed) each
  configuration's object differs from the start's in 16 bytes, the layout
  hash's two words, and its code (`__TEXT,__text`) is the start's byte for
  byte. `scripts/native-sends.txt` and `native-cc`'s ceiling unchanged.
- **The A/B with the three switches off** (`ab-control/` the start against
  itself, `ab-head/` the start against 63a7ef5's tree): interpreted rows at
  1 worker 0.998 to 1.003 (the control 0.995 to 1.007), at 8 workers 0.971
  to 1.050 (the control 0.946 to 1.062); `--jit hot` rows at 1 worker 0.977
  to 1.029 (the control 0.965 to 1.048), at 8 workers 0.866 to 1.054 (the
  control 0.894 to 1.092). No row past the control's spread. The loop at
  32 mod 64 on the start, 0 mod 64 on the head. `st-closures` at 1 worker
  1.003 interpreted and 0.997 under the JIT.
- **By hand**: the Linux VM pieces on 15b99ae (`gates/linux-1.txt`: 725
  tests a piece, 0 failed, loaded 12 of 12); the new suites under the
  sanitizer beside twelve loops on 63a7ef5 (`gates/tsan-new.txt`, 52 tests,
  0 reports, 12 of 12 alive) and in a release build (`release-new.txt`);
  every test bundle on 63a7ef5 (`gates/bundles-plain.txt`, 712 + 252 + 43
  and the random and resume shards, 0 failed); `just seeded`, `native-late`,
  `native-memory`, `lower-test` (32 of 32), `just ios-check` (0 warnings) and
  `just apps` on 63a7ef5; `just model-check` 96 tests (unchanged: no
  protocol changed, the step 2 table); `scripts/check-tier-test.sh` 268
  checks (`gates/check-tier-test.txt`).

### The tier

- `just check` on c355131 (the final code is 63a7ef5; c355131 adds this
  doc's earlier hunks), core tier, 24 gates: `failed=0` in 11 146 s
  (`check/gates.log`, last line `2026-12-15 00:23:23 c355131 check-tier
  done core failed=0 11146s`), every gate `leftover=0`. Part 1b's second
  tier (`~/kajo-scratch/inlining/v1/part1b/check-2/gates.log`) took
  11 289 s. Gate times against it: `tsan-load` 3618 s against 3487,
  `swift-test-load` 699 against 688, `linux` 1773 against 1727, `fuzz` 678
  against 654, `arc-check` 129 against 108; `test-release` 112 against
  237, `seeded` 45 against 218, `soak` 304 against 363 (shorter here; why
  is not established, and nothing of this part removes a test from them);
  every other gate within 3 s of part 1b's but `jit-default`, 214 against
  232.
- Test counts in each test gate's shards: the VM shard 712 tests in 30
  suites (693 before), the compiler shard 252 in 51 (251), the tools phase
  43 in 6, the random shard 13 (12), the resume shard 2. `lower-test` 32
  of 32.
- Margins (`check/margins.md`): no THIN and no PAST row; the largest
  fraction is `protocol.process.frames.steps` at 0.63 in `tsan-load`.
- The tier's A/B (`check/ab.txt`; base 37e6cb3, the loop at 32 mod 64 on
  the base and 0 on the head, which the table marks): every row at 1
  worker 0.995 to 1.002 at instructions 1.000; at 8 workers 0.950 to 1.051
  (`ivars` 1.051 and `st-sends` 1.034 at instructions 1.001 and 1.000),
  inside the control's own spread at 8 workers (`ab-control/`: `ivars`
  1.062, `storeheavy` 1.052 of the start against itself).
- The matrices: the Mac's and the iPhone's `rc=0`; the iPhone's ring rows
  under `young=stw` missed 7 and 4 frames of 1200 with no fallback, the
  hog rows (no budget) 1192 of 1200 as always.

### What the next part should know

- The primitive helper is the largest kind of call left (19.4 million on
  K: primitives 132, 117, 136, 3, 124 first) and VT_EXEC 12.1 million
  (`pushClosure` 6.9, `class` 3.0, `pushNewArray` 1.2, the non-local return
  0.9). `KAJO_JIT_TALLY=1` prints them.
- A closure made in the VM (`pushClosure` through VT_EXEC) and then sent
  `value:` falls back to the VM when its block method has no code (786 000
  `value`s with nil on K): the blocks are compiled late or never.
- With the special sends on, `st-sends` (no special send made) is 8 to 12
  percent slower: read its hot function's disassembly with and without
  `LOWER_SPECIAL_SENDS` before the next rule.
- Anything put on the path of a call the VM answers 60 million times a run
  is priced at that count: a pointer test in `nativeSpecial` was 30
  percent of `st-closures`' cycles in the plain build.

## The main session's check of part 2

2026-12-15, by the main session while the owner was away, under
`~/kajo-scratch/inlining/v2/part2/verify/rule.txt` (written before the
agent started; Y1 to Y11). The record is
`docs/decisions/117-inlined-sends-part-2.md`.

### What the check found

- **Nothing wrong in the code read.** The three forms were read beside
  `specialFastPath` (`Sources/KajoVM/Interpreter/Special.swift`) and
  `integerArith`: each takes the VM's cases and no others, the
  division's floor rule is the VM's, and the `at:put:` form's store is
  the compiled store's own sequence with every slow half sent back to
  the VM as a whole `at:put:`. The special send hands `nativeSendSlow`,
  `nativePollSend` and the cache probe the selector, argument count and
  length the interpreter would.
- **The rule's reading stands.** The main session's own reader
  (`verify/rd.py`, written from the rule's text) gives the agent's
  ratios to four digits on all three runs and the same verdict: F. Its
  own launches of the kernel's tests with the agent's binaries, twice an
  arm and rotated (`verify/y8.txt`): the forms 0.953 of the wall clock
  and 0.979 of the CPU of everything off (the agent's 0.961 and 0.981),
  everything off 1.002 and 1.009 of the start.
- **The counts repeat.** With `KAJO_JIT_TALLY=1`: 39 370 506 calls for
  special sends with everything off and 21 698 788 with the forms (the
  agent's 39.36 and 21.75 million); the forms answered 17.6 million.
- **`st-sends` is slower every loop, not once a launch**
  (`verify/c1-look.txt`, three launches an arm with the agent's
  binary): with the special sends on the worker runs 9.07 billion
  instructions against 8.26 with everything off (the forms alone 8.38)
  and 1.235 billion cycles against 1.090 (1.119), while the compile
  thread's CPU is 11.6 ms against 5.6 (7.3). At most a fifth of the
  40 ms can be the later publication. Which instructions is not read;
  the next step reads the hot function with and without the flag.
- **The disassembly diff repeats** (`verify/y7/out/list.txt`, 37e6cb3
  against 63a7ef5): 424 compared, 421 the same, `interpret` (1543
  lines) and the plain wrappers among them, 3 differ, 10 unpaired.
- **The new suites once in a debug build** (`verify/y6-suites.txt`):
  passed, with the broken variants in the suite failing their checks
  (a truncating division, no read-only check, the wrong selector, a
  number sent). By hand: no bounds check stores past the end and the
  heap verifier reports (`y6-nobounds.txt`); the wrong argument count
  answers another object where the interpreter answers 155
  (`y6-argc.txt`).
- **The tier from its files**: `failed=0`, 25 gate lines each
  `leftover=0`, no THIN and no PAST margin; the A/B at 1 worker 0.995
  to 1.002 with the loop at 32 mod 64 on the base and 0 on the head.
  `seeded` (45 s against 218) and `test-release` (112 against 237) had
  warm builds: 0 and 11 compile lines against 14 and 24, the tests' own
  time 40.3 against 39.7 s and 96.3 against 97.5 s. The soak ran the
  same fourteen tests and one more.

### Corrections to "Part 2 as built"

- "The tier ... 24 gates": the log has 25 gate lines.
- "the iPhone's ring rows under `young=stw` missed 7 and 4 frames":
  three rows, 3, 7 and 4. The Mac's missed 4, 5 and 3.
- "why is not established" of the three shorter gates: see above.
- `SpecialFormsTests` has 13 tests. No VM test drives
  `LOWER_BROKEN_FORM_NO_CHECK` (the lowering's unit tests read that the
  flag changes the code).
- The Linux gate's VM pieces ran 726 tests in the tier (725 by hand on
  15b99ae).

### Found and not fixed

- `scripts/shell-report.py` counted 7 `hog` rows for the iPhone where
  the file holds 6: one line ends in two carriage returns and the empty
  piece is a row to it.
- `jit-default`'s check line reads "special forms on 4 of 2": each
  summary's native event is printed twice, and the check asks for at
  least 2 (`gl_check_jitdefault`), so one summary of the two with the
  forms on would pass it.
- `DevelopmentAnswersTests`' two tests that take the main thread run in
  the tools phase under no serialized parent.

### Not verified

The agent's Linux, sanitizer, seeded and release runs by hand were read
and not repeated. The forms were not run in an app. The main session's
look at `st-sends` is three launches an arm of one kernel.

## Part 2b: the special send's block

Briefed 2026-12-15 by the main session while the owner was away, after
decision 117. Part 2 built the special send made in compiled code and
left it off: `st-sends`, a kernel in which no special send is made, ran
8 percent slower with it on. This part finds which instructions, makes
the special send's block small, and lets the rule decide the special
sends and inlining again. A small core module; one build agent.

### What the main session's look says

Launches of its own with part 2's binary, after the record
(`~/kajo-scratch/inlining/v2/part2b/look/`; three or two launches an
arm, one kernel: a lead, not a verdict).

- **The cost is paid every loop.** `st-sends` at ten times its length
  (`sends10/`, `c10.txt`): with the special sends on 3368 ms against
  3028 (1.112), the worker's instructions 86.46 billion against 79.39
  (1.089), cycles 1.113. That is 17.7 instructions more for each of 400
  million iterations, and an iteration runs seven special sites (six in
  the loop, one in the callee). No special send is made.
- **The forms alone cost nothing in steady state**: 0.997 in time and
  1.000 in instructions at ten times the length. Their 1.034 on the
  short row was paid once a launch.
- **On the short row about a third is paid once a launch**: with the
  special sends on the last publication comes 11 ms later (48.3 against
  37.1 ms), with 150 000 more crossings into unbound code and 310 000
  more interpreted sends meanwhile (`line-off.txt`, `line-FS.txt`).
  Decision 117's "at most a fifth" counted the compile thread's CPU
  only and is corrected there.
- **The fast path's IR does not change with the flag.** The lowering
  reads `LOWER_SPECIAL_SENDS` in two places: `Plan::new` (under
  `LOWER_INLINE` only) and `special_slow`, which is each special site's
  slow block. With the flag that block holds a test of the receiver's
  kind and a whole send (`send_sel`: the flush, the poll test, the
  count, the cache probe, the activation's tail call and the slow tail
  calls) where it held one tail call of `k_special`.
- **Refuted: the blocks' place.** `special_slow` makes its blocks with
  `create_block()` inside a cold block's closure, so they are not
  marked cold. A scratch lowering that marks every block made there
  cold (`look-cold.diff`, never committed) compiled 40 100 bytes
  against 40 420 and ran the same instructions (9.01 to 9.13 billion
  against 8.90 to 9.11).
- **The suspect left, one candidate:** more values live across a larger
  function take callee-saved registers, and Cranelift has no
  shrink-wrapping, so each hot function entered an iteration saves and
  restores them (decisions 82 and 83 met this twice).

### Step 0: what part 2 left

Each its own commit, a test first where one can fail.

1. **`jit-default` counts a summary once.** `gl_check_jitdefault`
   counts lines that say the forms are on and asks for 2; each summary
   prints its native event twice, so one summary of the two passes.
   Count each summary once and fail when either lacks the forms or a
   form's answer; `check-tier-test` gets the fixture (one summary on,
   one off, must fail).
2. **`shell-report.py` counts no row from an empty piece of a line**
   (a line that ends in two carriage returns made 7 `hog` rows of 6);
   `check-tier-test` gets the fixture.
3. **The paths part 2 reached by no test**, each by holding the state:
   the post-store check's half of the `at:put:` form (a receiver being
   relocated, as `aLoweredStoreIntoARelocatingObjectTakesTheConflictsSlowPath`
   holds it), with `LOWER_BROKEN_FORM_NO_CHECK` failing a named check
   or by hand with its message; a stepped Process at a special send; a
   callee replaced while a worker is held inside at a special site.
4. **`DevelopmentAnswersTests`' tests that take the main thread** under
   the serialized parent, if the tools phase runs them beside others
   that take it; with `KAJO_MAIN_HOLD_S` say whether a `session.open`
   with no reply (decisions 102 and 114) is forced that way, or that it
   is not.

### Step 1: read

Get the compile thread's code for `UndefinedObject>>run:of:` and
`Adder>>step:` of the `st-sends` image with the forms alone and with
the special sends (a dump by hand of what a batch publishes, or the
lowering's object front fed the same facts and flags; a scratch patch
is enough and is kept as a diff). Disassemble both. Name the
instructions that the loop's path runs with the flag and not without,
and count them against 17.7 an iteration. Write the finding into the
doc before step 2's code. If it is not the registers, say what it is;
the candidate below is then judged again.

### Step 2: the block made small

The first candidate: a special site's slow block is one tail call of a
shared function that reads the receiver from the frame, tests its kind
and goes on to `k_special` or to the shared send helper, with
everything the two need in the call's three words. No send's code at
the site. Where a site has a guessed callee that can be inlined (part
2's step 2), that site may keep its inline code; say how many sites
that is on the two test rows.

Measured on the ten-times row by the worker's instructions before the
rule is run: the special sends on within 0.5 percent of the forms
alone. If the first candidate does not reach that, what step 1 named
decides the next; two candidates at most, then the part is recorded as
it reads.

The tests of part 2 hold: the special send's answers, counts and
broken variants, the random programs under the special sends. A new
shared function has the lowering's unit test and a test that reaches
each of its ways out.

### The default

Decided by `~/kajo-scratch/inlining/v2/part2b/rule.txt`, written before
the agent starts (its time and hash beside it): part 2's rule with the
forms alone as the baseline, the ten-times row added, a gain taken in
the wall clock or the CPU with no cost in the other, and the lowest
wall clock on the kernel's tests choosing among passing candidates.
The agent runs it as written and turns on what it says in one commit,
with the tests that read a default changed in the same commit and
`jit-default` asking for what is on.

### Bar

- `interpret` identical instruction for instruction; the disassembly
  diff of the hot path's objects on the final code commit.
- With the switches at their defaults, no interpreted and no
  `--jit hot` row of the A/B slower past the start's own spread.
- `kajo aot`'s objects the start's, byte for byte, unless a shared
  function is added to every module; then said with the bytes.
  `scripts/native-sends.txt` and `native-cc`'s ceiling unchanged.
- The interface and the facts keep their versions unless the shared
  function needs a new slot or fact; then an older module is refused
  with a test.
- The core tier `failed=0`; `lower-test`; before the tier, by hand: the
  Linux VM pieces, the new tests under the loaded sanitizer and in a
  release build, `just ios-check` and `just apps` if any `unsafe`
  expression is new.

### Choices this brief builds as recommended

The owner may reverse each.

1. The special sends are decided again by a rule whose gain clause
   takes the wall clock (the rule's change 3).
2. If the rule names inlining too, it is turned on with the special
   sends, after step 0's tests.
3. The helper's calls and closures made in the VM wait for the part
   after this one.

## Part 2b as built

### What is not met, said first

- **The core tier read `failed=1`** (`check/gates.log`, on f38f265, code
  4ee44f0): `matrix-iphone` failed in 66 s before any row, at the iOS
  shell's build: xcodebuild found no device for the destination, with
  "CoreSimulator is out of date. Current version (1174.21.0) is older
  than build version (1215.3.0)" and the CoreDevice plug-in failing to
  load (`check/matrix-iphone/build.txt`). `/Applications/Xcode.app`'s
  folder changed at 02:38 this night; `just apps` and `new-check` built
  with xcodebuild in the same tier at 05:12 and 05:46 and passed. A
  `devicectl list devices` by hand did not answer in 120 s and was
  stopped. Nothing of this part touches the iOS build; the machine's
  Xcode needs the owner. The iPhone matrix was not measured; the tier was
  not run again.
- **Three single A/B rows of my own A/B (`ab-head/`) past the control's
  spread by the letter**: interpreted `alloc` at 1 worker 1.011 (control
  up to 1.005; instructions 1.000, identical code), `st-sends` at 8
  workers 1.087 (control 1.083), and under `--jit hot` at 8 workers
  `arith` 1.094 and `sends` 1.070 (control up to 1.066). The tier's own
  A/B (`check/ab.txt`) reads 0.994 to 1.003 at 1 worker and 0.980 to
  1.016 at 8, inside the control; the `--jit hot` rows were not run by
  the tier.
- **`k_special_send` has a frame** on every call (`stp x29, x30`, `stp
  x19, x20`): about eight instructions for each special send made
  natively (19.6 million a run of K). Not a bar item; no second
  candidate was built because the first met the bar.
- **A growing margin**: `random.inlineEdge.collectEveryAllocation.inline-replacing`
  took 200 seeds of its 300 under the loaded sanitizer in the tier (94 in
  part 2's tier, 161 by hand), now that the inlining suites run with the
  special sends on by default. Not THIN (0.67).
- **Step 0 item 4**: the no-reply of `session.open` is not forced by a
  held main thread; its cause is not established.
- **Step 1's reading** is of the lowering's object front (position
  independent) fed the compile thread's facts, not of the code the memory
  front wrote; the hot paths have no address that differs.

Built 2026-12-15 by part 2b's build agent, from 8b4d3ba. The prompt is
`~/kajo-scratch/inlining/v2/part2b/prompt.md`; every raw file named below
is under `~/kajo-scratch/inlining/v2/part2b/`. Toolchain: swift.org 6.4.2
first on PATH.

### Step 0

1. **`jit-default` counts a summary once** (08634c1). Each `kajo test`
   summary prints its native event twice (the event stream's line and
   `native: `); `gl_check_jitdefault` counted lines, so one summary with
   the forms on and one with them off passed. It now counts the
   `native: ` lines, asks for exactly 2, and for the forms on and
   answering in both. `scripts/check-tier-test.sh` has five cases; on the
   start's `gates-lib.sh` the three that must fail on the forms pass
   (`step0/item1/start.txt`), on the head all five read as they should
   (`step0/item1/head.txt`); part 2's own gate output passes the new check
   (`step0/item1/part2-jit-default.txt`).
2. **`shell-report.py` counts no row from an empty piece** (d4a4011). A
   line ending in two carriage returns split into the line and an empty
   piece, which was a row; a piece with no field is skipped now. The
   fixture (two `hog` rows, the first ending `\r\r\n`) reads 3 rows on the
   start and 2 on the head (`step0/item2/fixture.txt`); part 2's iPhone
   matrix reads 6 `hog` rows where it read 7. `scripts/check-tier-test.sh`
   has 274 checks (`step0/check-tier-test-1.txt`).
3. **The three paths part 2 reached by no test** (09890c4,
   `Tests/KajoVMTests/Native/SpecialPathsTests.swift`, six tests; each
   path reached by holding the state, each broken variant a test of the
   suite whose line shows the head's check failing;
   `step0/item3-head-1.txt`):
   - the `at:put:` form into an Array (`(global 8)` of the relocation
     tests' sparse cycle) held RELOCATING after its copy by the
     relocation tests' step functions: the form's post-store check sends
     the store to the VM (`slowAtPut=1`, `formAtPut=0`), whose store
     waits for the switch (not done 20 ms later) and is redone into the
     new body (`storesRedone=1`, the slot 9). With
     `LOWER_BROKEN_FORM_NO_CHECK` the form goes on at once (`formAtPut=1`)
     and the slot after the switch is not 9: the store was lost in the
     old body;
   - a Process that steps itself (primitive 158) from compiled code just
     before a special `=` that compiled code sends natively: the
     primitive helper takes `nativeContinue` (`primAfterStop=1`), the
     frame goes to the interpreter (`toInterpreterStepping=1`), the step
     stops at the second `=` (`stepStops=1`) and no special send is made
     natively (`specialSendsMade=0`). With `goOnIgnoresStops` the helper
     goes on in compiled code and the special send is made there
     (`specialSendsMade=1`, `primAfterStop=0`; its poll stops the step,
     so the answer is the same);
   - a loop whose special `=` runs its guessed callee `Object>>=` inline,
     held inside the VM's `size` (VT_SPECIAL, the wrapper hook of kind
     special): the callee is replaced and dies (`nativeDepUnboundDeath=1`),
     the loop is unbound, and the released worker goes on interpreted (no
     inlined body and no VT_SPECIAL call of the loop's code after the
     held one; `leftAfterStop=0`, the verifier silent). With
     `depDeathKeepsGroup` the loop stays bound, the worker goes on in its
     code (1000 more VT_SPECIAL calls) and the verifier names the dead
     dependency. The old inlined body itself does not run there either:
     its compare against the new callee fails (the send's own lookup is
     the check).
4. **`DevelopmentAnswersTests`' main thread** (d754eee). The tools phase
   (`scripts/test-bundles.sh`) runs `ToolsTests`, `PhoneTransportTests`,
   `ProjectDirectoryTests`, `DebuggerProtocolTests` and
   `DevelopmentAnswersTests`; of their files only
   `DevelopmentAnswersTests.swift` has tests of the main actor (two, in
   its own serialized suite), and `MainThreadSuites` runs in the compiler
   shard, another process. So nothing beside them takes the main thread
   and they are not nested. The two tests that had a `session.open` with
   no reply (decision 102's
   `anErrorWithNoClientStopsAndALaterClientFindsIt`, decision 114's
   `aSavedImageKeepsItsStops`) mark the forcing seam; with
   `KAJO_MAIN_HOLD_S=70` the main thread held from the session's start,
   `session.open` answered in 0.007 s in both and both passed
   (`step0/item4-A-hold70.txt`, `item4-B-hold70.txt`,
   `item4-finding.txt`). A held main thread does not force that
   no-reply; its cause is not established.

### Step 1: which instructions

Read 2026-12-15 on 09890c4's code (the start's lowering). The compile
thread's facts for `st-sends` were dumped by a scratch patch
(`step1/dump.diff`, never committed) with the forms alone (F) and with
the special sends (FS); they are the same bytes in both arms. A scratch
front (`step1/dumper/`) gave them to the lowering's object front with
each arm's flags, and `otool -tvV` disassembled the objects
(`step1/F-1.s`, `FS-1.s` for `UndefinedObject>>run:of:`, `F-2.s`,
`FS-2.s` for the three `step:`). The object front is position
independent and the memory front is not; the hot paths below have no
address that differs.

An iteration runs three of the functions: `kn_R0_61` (pc 61 to the send
of `step:`, a tail call of the callee's activation), the callee's
activation and body, and `kn_R0_81` (the return's resume point, pc 81 to
the backward jump, a tail call of `kn_R0_61`). Traced on the path the
loop takes (`step1/trace.py`, `step1/trace/`):

| function | F | FS | more |
|---|---:|---:|---:|
| `kn_R0_61` | 84 | 91 | +7 |
| `kn_R0_81`, `k` not wrapping (2 in 3) / wrapping (1 in 3) | 44 / 46 | 55 / 56 | +11 / +10 |
| each callee, activation and body | 26 + 42 | 26 + 42 | 0 |
| an iteration | 196.67 | 214.33 | **+17.67** |

Against the look's 17.7: the ten-times row with this binary reads 17.8
(`step1/sends10-start.txt`, two launches an arm).

The instructions FS runs and F does not (`step1/finding.txt`):

- `kn_R0_81`: a frame, `stp x29, x30` / `mov x29, sp` / `str x19` on entry
  and `ldr x19` / `ldp x29, x30` before the tail call (5); copies of
  `hdr` into and out of `x19`, a callee-saved register (`mov x19, x3`
  once and `mov x3, x19` four or three times); one more `b` on the path
  that does not wrap.
- `kn_R0_61`: register copies, no frame: `mov x10, x3`, `mov x15, x4`,
  `mov x0, x10` three times, `mov x0, #0xf`, `mov x4, x15` twice, one
  `mov x8, x3` fewer.

So the suspect was half right. The cost is the register allocator's: the
whole special send emitted in every special site's slow block (the forms'
slow halves and every comparison's and arithmetic's) gives the function's
parameters `hdr` and `fp` many more uses; their live ranges are split and
the copies land on the hot path (13 of the 17.67), and in `kn_R0_81` one
split takes a callee-saved register, whose save and restore with no
shrink-wrapping is a frame on every entry and exit (5). No instruction of
the slow blocks runs (no special send is made). The first candidate (the
slow block as one tail call of a shared function, the shape `k_special`'s
call has) answers this cause: the hot function then has the uses it has
with the forms alone.

### Step 2: the block made small

One candidate, built in 7d11f80; it reached the bar, so no second was
built.

- **The site.** Under `LOWER_SPECIAL_SENDS` a special site whose slow block
  would make the send (an opcode of kind 1 to 3, not extended, its
  selector in the facts, a resume index after it, one byte long) and that
  has no guessed callee to inline flushes its operands and tail-calls the
  shared `k_special_send` with three words: the packed word `k_special`
  takes (next, d, dn, index << 8 | argc), the continuation, and the
  selector's oop | resume << 32 | kind << 56 (`F::special_slow`,
  `lower/src/lib.rs`). That is the shape `k_special`'s own call has, so
  the hot function has the uses it has with the forms alone. A site with
  a guessed callee to inline keeps the send in the method (part 2's
  code): on the two test rows that is 69 special sites of 937 that make
  the send (K) and 70 of 1052 (T), counted under all three switches by a
  scratch copy of the lowering over the batches' dumped facts
  (`step2/count/sites.txt`, `count.diff`).
- **The shared function** (`k_special_send`, defined only with the flag,
  so `kajo aot`'s objects keep their bytes): the receiver read from the
  flushed frame, the test `specialFastPath` makes for the selector's kind
  (a SmallInteger or SmallFloat, or an object of Float or either
  LargeInteger class, for the arithmetic and the comparisons; exactly an
  Array or a ByteArray for `at:`, `at:put:`, `size`; a BlockClosure for
  the `value`s), then `k_special` with the first two words as they came,
  or the count `W_NSPECIAL_SENDS` and the send with `k_send`'s body,
  factored into `send_helper` (the poll, `k_poll_send`; the count; the
  probe; the native activation; `k_send_rest` for a miss or a callee with
  no code). It holds no ordinary call: the lowering's unit test
  `a_special_site_is_one_tail_call_of_the_shared_send` reads its IR (only
  `return_call`s) and that it is defined only with the flag. Its
  disassembly (`step2/dis/k_special_send.s`) has a frame (`stp x29, x30`,
  `stp x19, x20`) on every call, paid only where a special send leaves
  the method (19.6 million times on K): no shrink-wrapping, as decision
  83 found for the send helper. The broken variants of part 2 (a wrong
  selector, one argument fewer, a number sent) live in the site's word
  and the function; `SpecialSendsTests` still fails each as it did.
- **Its ways out, each reached** (`SpecialSendHelperTests`,
  `step2/helper-tests-1.txt`): `k_special` (`3 = #foo`: one VT_SPECIAL
  call for `=`, no send made), `k_send_rest` (an object whose `=` has no
  code: the send made, one slow call, no native activation), the native
  activation (the callee compiled: the send made, `nativeSends` 1, no slow
  call, twice), `k_poll_send` (under `stopEveryPoll`: one stop more than
  the control `3 = 3`, which polls nothing).
- **The ten-times row** (`step2/sends10-c1.txt`, three launches an arm,
  7d11f80's lowering with the start's Swift): the worker's instructions
  with the special sends on 79.401 billion (median) against 79.281 with
  the forms alone: **1.0015** (the bar: within 0.5 percent; part 2's code
  read 1.089). The traced hot paths are F's to the instruction: 84 in
  `kn_R0_61`, 44 and 46 in `kn_R0_81` (`step2/trace/`); the hot functions'
  code with the forms alone is the start's byte for byte (`F-1.o`,
  `F-2.o`). The compile thread's code for `st-sends` is 24 304 bytes
  against 40 420 with part 2's sends and 22 500 with the forms alone.
- **What it costs the rows that gain** (`step2/cost-read.txt`, five
  launches an arm, four arms rotated, before the rule): the candidate
  against part 2's code, both with the special sends on: K wall 1.0035,
  CPU 0.9629; T wall 1.0044, CPU 0.9797. The wall clock's gain is kept
  and the CPU's is larger (against the forms alone on the same binary: K
  0.944 and 0.963, T 0.970 and 0.957).

### The default: the rule

The rule is `~/kajo-scratch/inlining/v2/part2b/rule.txt` (sha256
537b86841048dce6d309ac6333a056926cdafcf95416637aa8ecd31b13d2a34e, the
same as `rule-hash.txt` at the run; no word changed). H is a plain
release `kajo` of 7d11f80 (step 2's code; the only code commit after it
is the default's, which changes no lowering and no `kajo aot` byte) with
its lowering; S the same of 8b4d3ba (`rule/S-tree/`, the starting
commit, whose code is bed444f's). Each made its own images
(`rule/images.sh`; st-sends at ten times its length from
`look/sends10/`). The launcher and the reader are part 2's copied and
changed for the arms, the row C1x, P1's gain in either quantity, the
control's counters and the default's choice; their hashes and time,
01:10:09, were noted before the first launch
(`rule/launcher-reader-time.txt`). Every row was tried once in every arm
and the interpreter's answers read first (`rule/ref.txt`, 01:10 to
01:13); the block ran 01:13:27 to 01:29:30 with nothing of Kajo beside it
(`rule/run1.txt`, 315 launches), and `rule/read.txt` is its reading.

| row | q | bound | FS/F | FSI/F | FS/start | FSI/start | F/start |
|---|---|---:|---:|---:|---:|---:|---:|
| K | wall | 0.015 | 0.9351 | 0.8966 | 0.9314 | 0.8930 | 0.9961 |
| K | CPU | 0.015 | 0.9527 | 0.9467 | 0.9475 | 0.9416 | 0.9946 |
| T | wall | 0.015 | 0.9696 | 0.9450 | 0.9702 | 0.9456 | 1.0006 |
| T | CPU | 0.015 | 0.9560 | 0.9292 | 0.9568 | 0.9300 | 1.0008 |
| C1 st-sends | wall | 0.0287 | 0.9974 | 0.9914 | 1.0014 | 0.9953 | 1.0039 |
| C1 | CPU | 0.0273 | 0.9954 | 0.9927 | 1.0000 | 0.9973 | 1.0046 |
| C1x st-sends x10 | wall | 0.015 | 1.0005 | 0.9996 | 0.9999 | 0.9990 | 0.9994 |
| C1x | CPU | 0.015 | 1.0006 | 0.9997 | 1.0001 | 0.9993 | 0.9995 |
| C2 st-ivars | wall | 0.015 | 1.0074 | 0.9958 | 1.0001 | 0.9886 | 0.9927 |
| C2 | CPU | 0.015 | 1.0096 | 0.9985 | 1.0002 | 0.9892 | 0.9907 |
| C3 st-closures | wall | 0.019 | 1.0098 | 0.9982 | 1.0087 | 0.9971 | 0.9990 |
| C3 | CPU | 0.0183 | 1.0099 | 0.9992 | 1.0088 | 0.9982 | 0.9989 |
| M (reported) | wall | 0.0292 | 0.5639 | 0.3522 | 0.5638 | 0.3522 | 0.9999 |
| M | CPU | 0.029 | 0.5655 | 0.3563 | 0.5653 | 0.3562 | 0.9996 |

- FS: P1 YES (K wall 0.9351 and CPU 0.9527, T 0.9696 and 0.9560, each
  a gain in both quantities); P2 YES (C1, C1x, C2, C3 are controls for
  it: no special send made and none inlined, the forms answering on C3;
  none above its bound anyway); P3 YES (highest C3 1.0088 against
  1.0183); P4 YES (K 17.5 million form answers and 19.6 million special
  sends made, T 23.7 and 28.8 million); P5 YES (1.0005 and 0.9977); P6
  YES. Passes.
- FSI: P1 YES (K wall 0.8966, CPU 0.9467; T 0.9450, 0.9292); P2 YES (the
  same controls); P3 YES (highest C3 0.9982); P4 YES (inlined bodies 27.6
  million on K, 39.8 million on T); P5 YES (1.0169 and 1.0149 against
  1.10); P6 YES. Passes.
- The default: of the two that pass, FSI has the lower median wall clock
  on K; FS is not within the bound of FSI (K wall 0.9351 against 0.8966),
  so not FS. **The default the rule names is FSI: the forms, the special
  sends and inlining on** (4ee44f0).
- Near: FS's P2 on C2 (wall 1.0074, CPU 1.0096 against 1.015, by less
  than the twin's 0.012), a control row failing nothing; read the other
  way the default is the same. No bound came from an outlier (range/2 at
  most 0.029, on C1 and M), so every cost clause could have read NO.
- The twins against the start on every row (the part with its switches at
  the start's defaults): every row inside its bound (highest C1 CPU 1.0046
  against 1.0273, T CPU 1.0008 against 1.015).

The default's commit (4ee44f0): `NativeJitConfig.specialSendsByDefault`
and `inlineByDefault` are true; `theDefaultsAreTheRules` asserts the
three; `formsRuntime` names the special sends off (one test of
`SpecialFormsTests` counted VM calls of `size` on an object the special
sends now take; the only failure of every test bundle run on the flipped
defaults, `step3/bundles-1.*.txt`); `jit-default` asks each summary's
native event for the special sends on and made and inlining on and run
(three more cases in `scripts/check-tier-test.sh`, which the previous
check passed, `step3/jitdefault-block-before.txt`; 277 checks). The gate
by hand on 4ee44f0: "special sends on 2 of 2, made 2 of 2, inlining on 2
of 2, inlined 2 of 2" (`gates/jitdefault/out.txt`).

### Measured and checked

- **`interpret` and the hot path** (`disasm/final/list.txt`, 8b4d3ba's
  sources against 4ee44f0's, `-enable-testing` release builds): 433
  functions compared, 433 the same, none unpaired; `interpret` among them
  (1543 lines), and the wrappers `nativeSpecial`, `nativeSendSlow` and
  their counted forms. No Swift of the hot path changed: the part's code
  is the lowering's and two static defaults.
- **`kajo aot`'s objects** (`runs/aot/aot-cmp.txt`): the kernel image's
  object by 4ee44f0's `kajo` and lowering and by the start's, in the three
  configurations of `native-check`, on one image and on each side's own:
  0 bytes differ in all six (4 735 016, 15 187 016 and 14 829 064 bytes).
  `k_special_send` is defined only under `LOWER_SPECIAL_SENDS`, which
  `kajo aot` never sets, and `k_send`'s body moved into `send_helper`
  with no change of its code. `scripts/native-sends.txt` and
  `native-cc`'s ceiling are unchanged.
- **Versions**: the interface (6) and the facts (4) keep theirs: the shared
  function needs no new slot of the interface and no new fact (the
  selector's oop and the resume index travel in the site's word). No
  older-module test is owed.
- **The model**: unchanged and passing (`gates/model-check.txt`, 96
  tests): no protocol changed; the shared function runs the plain send's
  own code and ways out (part 2's table of the send's slow paths holds as
  it was).
- **By hand on 4ee44f0** (each file's time beside the commit's, 01:43):
  `scripts/lower-build.sh test` 33 of 33 (01:48, `gates/lower-test.txt`;
  32 before, the new unit test); `just model-check` (01:49); `just
  seeded` ok in 260 s (01:49 to 01:54, `gates/seeded.txt`); `native-late`
  and `native-memory` rc 0 (01:54 to 02:00, `gates/native-late.txt`,
  `native-memory.txt`); the `kajo aot` comparison (01:47); the
  disassembly diff (01:48 to 01:52); `jit-default` by hand (01:43 to
  01:47, `gates/jitdefault/out.txt`); the new and changed suites under
  ThreadSanitizer beside twelve loops (01:57 to 02:23,
  `gates/tsan-new.txt`: 66 and 14 tests passed, 0 reports, 12 of 12
  loops alive at the end; the largest margin
  `random.inlineEdge.collectEveryAllocation.inline-replacing` 161 of 300
  seeds) and in a release build (02:23, `gates/release-new.txt`, 44
  tests); every test bundle with the flipped defaults before the default's
  commit (01:30 to 01:42, `step3/bundles-1.*.txt`: 720 + 252 + 43 tests and
  the random and resume shards, one failure, fixed in the commit).
- **Before the tier, by hand**: the Linux VM pieces on c775e9d (code
  4ee44f0; 02:43 to 03:08, `gates/linux-1.txt`): `vm-tests` and
  `vm-tests-load` 734 tests each, 0 failed, one finding skipped as before,
  0 sanitizer reports, 12 of 12 loops alive; `just ios-check` 0 warnings
  and `just apps` rc 0 (03:08 to 03:13, `gates/ios-check.txt`,
  `apps.txt`; the part's new `unsafe` expressions are in test files only);
  `scripts/check-tier-test.sh` 277 checks ok (`step3/check-tier-test.txt`).
- **The A/B with the switches at their defaults** (`ab-control/` the start
  against itself from a local clone at 8b4d3ba, `ab-head/` the start
  against the head, c775e9d's tree, code 4ee44f0; `scripts/ab.sh` and
  part 1a's `abjit.sh`, which has no execute bit and ran through `zsh`
  after a first rc 126; `ab-control/run.log`). The loop at 0 mod 64 on
  both sides of both (`interpret` at 0x10003f240). Interpreted rows at 1
  worker: the control 0.998 to 1.005, the head 0.997 to 1.011: `alloc`
  1.011 is past the control's spread by 0.006 at instructions 1.000
  (cycles 1.008, fastest launches 2829 against 2845 ms, 1.006); the
  interpreted kernels run no changed code (the head's code section is 32
  bytes longer, after `interpret`: the defaults' code). At 8 workers the
  control 0.967 to 1.083, the head 0.966 to 1.087: `st-sends` 1.087, past
  by 0.004 at instructions 1.002 (fastest 179 against 182). `--jit hot`
  rows (the start's defaults against the head's, so the head runs the
  special sends and inlining): at 1 worker the control 0.981 to 1.032,
  the head 0.970 to 1.014, inside; at 8 workers the control 0.911 to
  1.066, the head 0.799 to 1.094: `arith` 1.094 at instructions 1.063
  (fastest 37 against 39 ms, 1.054) and `sends` 1.070 at instructions
  0.998 (fastest 121 against 121) are past the control's spread. No row
  at 1 worker is past in the `--jit hot` rows; three single rows are past
  by the letter, said first.

### The tier

`just check` on f38f265 (code 4ee44f0; the commits after it are this doc
only), core tier, 25 gates: `failed=1` in 10 957 s (`check/gates.log`,
last line `2026-12-15 06:14:50 f38f265 check-tier done core failed=1
10957s`), every gate `leftover=0`, the one failure `matrix-iphone` above.
Part 2's tier took 11 146 s. Against it: `tsan-load` 4094 s against 3618
(its random shard 3356 s against 2675: the inlining suite with a
replacing thread took 200 seeds where it took 94); `test-release` 242
against 112 (a cold build, 144.6 s against 0.5; the tests' own time 80 s
against 96); `seeded` 258 against 45 (a cold build); `swift-test-load`
737 against 699; `linux` 1546 against 1773; `matrix-iphone` 66 against
940 (it failed); every other gate within 40 s. Test counts: the VM shard
720 in 32 suites (712), the compiler shard 252, the tools phase 43, the
random 13, the resume 2; `test-release` 720 and 295; Linux 734 a piece;
`lower-test` 33 of 33; the fuzzers 2.05, 3.09, 0.75 and 1.93 million
runs. No sanitizer report. Margins (`check/margins.md`): no THIN and no
PAST row. The Mac matrix: 159 rows, the `scenarios` rows missed 10 frames
in 3 rows, the `hog` rows (no budget) 3579 as always, no fallback.

### What the next part should know

- The primitive helper's calls and the closures made in the VM
  (`pushClosure`, `pushNewArray` through VT_EXEC) are as part 2 left them
  (19.4 and 12.1 million on K); this part did not touch them.
- A shared function in Cranelift pays a frame when its body needs a
  callee-saved register; `k_special_send`'s does. Moving the kind test
  before anything that needs one, or a function per kind, would remove it
  from the `k_special` way at least.
- The special sends and inlining are on by default under `--jit`; tests
  that count VM calls of special sends name the switches they need
  (`formsRuntime`, `sendsRuntime`).

## The main session's check of part 2b

2026-12-15, under `~/kajo-scratch/inlining/v2/part2b/verify/rule.txt`
(written before the agent started). The record is
`docs/decisions/118-inlined-sends-part-2b.md`; what is not met is said
there first.

**What the check found.**

- The lowering's diff read whole. `k_special_send`'s tests are the inline
  code's and the VM's fast path's, kind by kind, and the words it hands
  the send are the words a send in a cold function hands `k_send`.
- Step 1's count read in the agent's traces by instruction kind: seven
  more register moves up to the send; after the return a pair and a
  register saved and restored, the frame pointer set, five more moves
  and a branch. 18 and 17 more, 17.67 an iteration.
- The rule's block read again by a reader written from the rule's text
  (`verify/rd2b.py`, `read-mine.txt`): the agent's ratios to four digits,
  both candidates pass, the same default, the same near clause.
- A plain release build of the head and launches of its own
  (`verify/z.py`, `z.txt`). On `st-sends` at ten times its length the
  special sends read 1.0001 and 1.0002 of the forms alone in the worker's
  instructions. On the kernel's 268 tests the head with nothing set says
  `jitSpecialSends=1 jitInline=1` and reads 0.892 of the wall clock and
  0.949 of the CPU of the forms alone, and 0.900 and 0.951 of the start
  (two launches an arm).
- The new and changed suites in a debug build, 43 tests in 5 suites
  (`verify/z5-suites.txt`); the lowering's unit tests 33 of 33; the gate
  scripts' test 277 checks.
- The disassembly diff of the hot path's objects, 8b4d3ba against
  4ee44f0 (`verify/z6/out/list.txt`): 433 compared, 433 the same,
  `interpret` with 1543 lines among them.
- The tier's files: every gate `leftover=0`, no THIN and no PAST margin,
  the test counts as the agent gave them, the Mac matrix's counts counted
  again.

**Corrections to "Part 2b as built".**

- The margin it calls growing is not shown to grow. The suite read 200
  seeds twice in part 1b's runs by hand, before the default changed; six
  kept runs of its present form read 94 to 258 of 300. It is thin by its
  rate, and it fails at 300.
- Xcode did not only change its folder at 02:38: it updated itself from
  27.2 (27B52) to 27.3 (27C47), read from the kept tool records, and the
  tier's `apps` and `new-check` ran on the new one.
- The rule's block ran on the commit before the final code commit; the
  rule asks for the final one. The two differ in the two defaults, which
  every arm spells out.

**Not verified.** The agent's runs by hand under the sanitizer, in a
release build, on Linux and under seeds; its `kajo aot` comparison; the
iPhone matrix, which did not run.

## Part 3: the VM's calls from compiled code

Briefed 2026-12-15 by the main session while the owner was away, from a
reader's facts (`~/kajo-scratch/inlining/v3/facts.md`, read at e0cf756;
a fact is checked in the code before it is leaned on) and from a count
of its own on the head (`~/kajo-scratch/inlining/v3/look/`, one launch a
row with `KAJO_JIT_TALLY=1`). The defaults are decided by a rule written
before the agent started (`~/kajo-scratch/inlining/v3/rule.txt`, with
its time and hash).

### Where compiled code still calls the VM

With the forms, the special sends and inlining on, a run of the
kernel's 268 tests makes 33.3 million calls from compiled code into the
VM (48.8 million on the development tests):

| way in | kernel's tests | what |
|---|---:|---|
| the primitive helper | 19.3 million | `String>>byteAt:` (132) 5.7, `Object>>slotAt:` (117) 4.6, `scalarSizeAt:` (136) 1.2, `basicNew:` (3) 1.1, `scalarAt:` (124) 1.1, `encode:at:` (128) 1.0, `basicNew` (4) 0.9, `byteSize` (133) 0.67, `sameBytesAs:` (121) 0.65, `bitAnd:` (54) 0.59, `classAt:` (118) 0.46, `replaceFrom:...` (38) 0.30, `copyFrom:to:` (127) 0.28, `identityHash` (19) 0.14 |
| VT_EXEC | 12.0 million | `push_closure` 7.1, `class_of` 2.9, `push_new_array` 1.2, `nonlocal_return` 0.83 |
| VT_SPECIAL | 1.9 million | `at:put:` the form does not take 1.27, `value`s on a closure whose block has no code 0.67 |

What the reader found about them (the facts' letters):

- A primitive the helper runs pays a `save`, a `restore`, a method held
  and released, a token compared and up to three out-of-line calls
  around a body that is five lines for `byteAt:` (A0b, B9, B10, S4).
  None of the fourteen has a quick path.
- After every instruction the VM runs through VT_EXEC, the method goes
  on in its cold function: a jump table over every pc and every operand
  loaded again from the frame, until the next send or backward jump
  (D6, D7, S3). 11.2 million times on the kernel's tests.
- `class_of` allocates nothing and stops nowhere; it needs the class
  table, which no layout constant reaches (D11, A21, S10).
- A block is compiled only when it is asked for itself, on a
  direct-mapped table of 512 lines that asks once for good; the run
  shows 58 734 evictions beside the 0.67 million `value`s on blocks
  with no code (F15 to F17, S9).
- No gate and no test reads a store table of code made under the JIT's
  flags (C18, S2).

### What is built

Compile thread only, as part 2: every new shape is under a flag `kajo
aot` never sets, and its objects stay the start's byte for byte. The
flags' bits 0 to 31 are taken; new ones start at 32 (J8).

**Step 0: leftovers, each its own commit.**

1. The random suite that is thin by its rate (decision 118:
   `randomProgramsAgreeWithTheirModelUnderTheHotJitInliningReplacingMethods`
   under `collectEveryAllocation`, 94 to 258 of 300 seeds). A forcing
   test holds what the chase waits for (a group unbound for a
   dependency while every allocation collects), with its broken variant;
   then the configuration is taken out of the seed chase, as part 3b did
   for `stopEveryPoll`. The chase's own rate is counted first (how many
   seeds of 300 unbind, in a plain build) and said.
2. A gate run says which Xcode it ran on: `gates.log`'s start line of
   each gate that calls `xcodebuild` or `devicectl` names `xcodebuild
   -version`'s two words, and the run's last line says when the version
   at its end is not the one at its start. `check-tier-test` has the
   case.
3. A store table of code made under the JIT's flags. The lowering's
   object front, given the JIT's flags (the forms, the special sends,
   inlining, and this part's), writes its table and
   `scripts/store-check.awk` reads it, in a test or in `native-cc`,
   whichever needs no new way into `kajo aot`'s options; `form_at_put`'s
   and `inline_store`'s heap stores are then rows that must be `stlr`s.
   Its broken variant: `LOWER_BROKEN_PLAIN_STORE`'s twin for a form's
   store, or the existing one if it reaches it.
4. `k_special_send`'s frame (decision 118). Moved off the `k_special`
   way, or the function split by kind, if the special-send micro kernel
   (`~/kajo-scratch/inlining/v2/part2/rule/m`) then runs at least 2
   percent fewer worker instructions and the kernel's tests no more;
   else not built and the reading said.

**Step 1: the price of one call, before any of step 2's code.** Micro
kernels in kasm or Smalltalk that do one thing an iteration (`byteAt:`,
`slotAt:`, a closure made and not called, `class`, `basicNew`, a `value`
on a block with no code) and their base; the worker's instructions and
cycles an iteration over the base, interpreted and under the hot JIT.
Each price is multiplied by the count above and set against the row's
whole: the table says what each step below can buy at most on the
kernel's tests. Written into the doc and committed first. A step whose
ceiling is under half a percent of the row is not built, and said.

**Step 2: primitives answered in compiled code** (`LOWER_PRIM_FORMS`).
A primitive method's activation function is today one tail call of
`k_prim` (B4). Under the flag the activation of a chosen primitive makes
the primitive's own checks, answers, and goes on at the caller's resume
point as `k_prim`'s "go on" does (B5), with no call of the VM; any
failed check takes `k_prim` as before, so the VM's code stays the one
place every refusal is decided. The first set, by count and by what
they need:

- 132 `byteAt:` (an object with the bytes bit, a SmallInteger index in
  the count field's range, not a long byte object);
- 117 `slotAt:` (not bytes, the index in range, and the barrier word 0:
  the VM's `keepAliveRead` runs only when it is not, I6);
- 133 `byteSize`, 54 `bitAnd:` on two SmallIntegers, 19 `identityHash`;
- 136 and 124 for a one-byte scalar (text, the offset in range, the byte
  below 0x80), every other case the VM's.

Each form takes only cases the VM's primitive answers without
allocating, stopping or failing, reads a body through the state word
just loaded (I9), and has a counter of its own in the worker's last
field. What a form needs that the facts lack (the classes of String and
Symbol, the Character immediate's shape) is a new constant; the facts'
version moves, and the interface version and layout hash with the
worker's new words. Not in the set: anything that stores (128, 38),
loops over bytes (121) or allocates (3, 4, 127).

If step 1 shows the send around the primitive (the flush, two indirect
tail calls, the operands loaded again) costing more than the helper, a
second candidate is the same forms at an inlined site: part 1b's
inliner takes a guessed callee whose primitive has a form, behind the
send's own lookup and compare. Built only then, and only after the
first is measured.

**Step 3: the instructions VT_EXEC runs** (`LOWER_EXEC_FORMS`).

- `class_of` in compiled code, if the class table can be read safely:
  the agent finds every writer of the table's storage and whether each
  runs in a stop; if so the worker gets a word that reaches it and the
  form is the VM's `classIndexOf` and one load; if any writer runs
  beside workers, `class_of` stays the VM's and only its continuation
  changes. Primitive 118 takes the same word if it is built.
- The pc after `push_closure`, `push_new_array` and `class_of` becomes a
  hot pc under the flag, so the method goes on in straight code. What
  that adds in compiled bytes is measured on both test rows before it
  is kept.

Allocating in compiled code (a closure, an Array, `basicNew`) is not
this part: it is the next one, with the nursery's words, their other
writers and the verifiers' expectations written down first (the facts'
section E is its start).

**Step 4: a method's blocks are compiled with it**
(`NativeJitConfig.blocksWithMethod`). When the compile thread reads a
method's facts it adds the block methods of its literal frame, and
theirs, to the same batch (each a method of its own with its own weak
slot, hash and line, as a requested block is today). The model is read
for whether a batch member that was not asked for needs anything a
request has (a slot under `requestLock`, the drop when it dies before
its turn); what the model lacks is added first. Its counters: blocks
added, and `value`s on a block with no code before and after.

**The defaults.** Each step is a switch that is off until the rule
names it. The rule's candidates are cumulative (the primitive forms;
those and the exec forms; those and the blocks); a step whose own
before and after on the two test rows shows a cost above the bound is
left out of the later arms, and said.

### Tests

- Each primitive form: its answer on every case of the primitive's own
  table (in range, out of range, wrong kinds, a long byte object, a
  read-only receiver where it matters, the barrier word set for 117),
  equal to the interpreter's; its counter; the VM called for exactly the
  cases the form leaves. A broken variant a form (a missing bounds
  check, the long-object test left out, 117 with the barrier word
  ignored) each failing a named check.
- 117 beside marking: a weak holder read through the form while a cycle
  marks, the state held, the referent kept alive by the VM's path; the
  broken variant loses it (the marking suite's keep-alive test is the
  model).
- A byte object relocated while a form reads it: the state held as the
  relocation tests hold it.
- `class_of`: every kind of receiver (each immediate, an object, a
  class, a metaclass), and a class defined and removed between two
  reads.
- The hot continuation: a method that makes a closure in a loop runs no
  cold function after the first iteration (a counter or the disassembly,
  said which).
- Blocks with their method: a block never asked for is bound when its
  method is; a block method that dies before the batch publishes is
  dropped; `value`s on unbound blocks fall on a kernel that makes them.
- The random programs under the hot JIT with the three switches on,
  tallies of their own, in the configurations part 2's suite runs.
- The store table under the JIT's flags (step 0), with this part's
  shapes in it.
- An older module refused at the bind (the interface version).

### The bar

- `interpret` and every checked function of the hot path the same, or
  each difference named with its reason; a new word of the worker is
  its last field.
- `kajo aot`'s objects the start's byte for byte in the three
  configurations; `scripts/native-sends.txt` and `native-cc`'s ceiling
  unmoved.
- The A/B beside its control, interpreted and under `--jit hot`, the
  loop's place printed on both sides; no row under two seconds decides
  anything.
- The rule's reading, and the defaults in the code what it names, with
  the tests that read a default and `jit-default`'s check changed in
  the same commit.
- The core tier on the final code commit. `matrix-iphone` fails at its
  build until the owner installs Xcode 27.3's device components; a tier
  whose one failure is that is said so and not run again.

### Questions, each built as recommended (the owner may reverse)

1. Primitives answered in the activation first, at an inlined site only
   if the price says so. Recommended: yes.
2. Allocation in compiled code waits for the next part. Recommended:
   yes; it is the largest single count (closures, 7.1 million) and the
   most delicate.
3. Blocks compiled with their method by default if the rule passes it.
   Recommended: yes; it is what a usual JIT does.
4. The foreign-function interface follows the allocation part.
   Recommended: decide after this part's numbers; the owner's order was
   the JIT, then the FFI.

## Part 3 as built

### What is not met, said first

- **The core tier read `failed=1`** (`check/gates.log`, on 2022328, code
  6885bbd): `matrix-iphone` at the iOS shell's build, as in part 2b's tier
  (Xcode 27.3's device components not installed; Xcode 27.3 (27C47) at the
  tier's start and end). The iPhone matrix is not measured; the tier was not
  run again.
- **The rule ran twice and the defaults changed twice.** Its first block (on
  883311d) named PEB and febf057 turned the three switches on. Then `just
  ios-check` found two expressions to mark `unsafe` (760bf9c), a code change
  after the block (431 bytes of the run line's report function moved), so
  the block ran again; the second block (on 760bf9c) named PE, and 6885bbd
  turned the blocks off again. `just ios-check` should have run before the
  rule, not after the defaults' commit. In the second block H is after the
  first defaults' commit; every arm spells its switches out.
- **The blocks compiled with their method are off by default**: their own
  gain on K is about one percent (0.986 of the wall clock in step 4), at the
  rule's bound, and the two blocks fell on either side of it.
- **The random programs reach no primitive form and no `class_of`** (they
  send none of the seven primitives and no `class`): the forms are reached by
  their own suites only; the part 3 random suite adds blocks (133 to 182 a
  configuration).
- **No byte object is held relocating under a form**: the relocation tests'
  sparse cycle makes Arrays, and `slotAt:` on an Array held RELOCATING is the
  test.
- **`class_of` has no broken variant**; its tests fail on the start only by
  the form's counter.
- **Not built, each by the brief's clause**: `k_special_send`'s frame (step 0
  item 4: 0.9995 of the micro kernel's instructions, the bar 0.98), the
  forms at an inlined site (the send around a primitive costs less than the
  helper did), primitive 118 (its ceiling about 0.2 percent, and adding it to
  P after P was measured would change the arm).
- **Step 3's hot pc buys nothing measurable on the two test rows** beyond
  `class_of` (10.9 instructions an iteration on the closure kernel, the rows
  inside the arms' spread) for 2.3 and 1.6 percent more compiled code, kept
  with the exec forms.
- **One interpreted A/B row is past its control by the letter**:
  `st-closures` at 1 worker 1.006 against the control's 1.005 at equal
  instructions; the head's loop moved from 0 to 32 mod 64.
- **Step 1's ceilings are against an estimated whole** (the worker's CPU at
  3.1 GHz), and the `value` kernel's price is net of a closure made in the
  same iteration.
- **The model lets the added block die only before it is bound** (after its
  worker is done); a bound block's death is the bound list's rule, modelled
  for the method.
- `scripts/lower-build.sh test` and `just model-check` ran by hand on
  febf057, before the final code commit (neither `lower/` nor `models/`
  changed after it; the tier ran both on the final code).

Built 2026-12-15 by part 3's build agent, from 61b21e9. The prompt is
`~/kajo-scratch/inlining/v3/prompt.md`; every raw file named below is under
`~/kajo-scratch/inlining/v3/`. Toolchain: swift.org 6.4.2 first on PATH.

### Step 0

1. **The thin random suite** (bf50367). The chase's own rate first, in a
   plain debug build with a scratch print per seed (`step0/item1-count.diff`,
   never committed; `step0/item1-count.txt`): of 300 seeds of
   `randomProgramsAgreeWithTheirModelUnderTheHotJitInliningReplacingMethods`
   under `collectEveryAllocation`, 5 unbound a group for a dependency (seeds
   16, 244, 258, 281, 288). The forcing test
   `DependencyTests.aDependencyThatDiesInAnAllocationsCollectionUnbindsTheGroup`
   holds the event: under `collectAtEveryAllocation` a compiled loop's
   dependency is replaced and dies in the collection of the host's next
   allocation (no collection is asked for); the group is unbound, the
   worker leaves at its next poll and the loop ends interpreted with its
   answer (`depUnboundDeath=1 failures=0`). Its broken variant
   (`depDeathKeepsGroup`, the test's second case) keeps the group and the
   verifier reports it (`failures=1`; `step0/item13-tests-1.txt`). The
   configuration is out of the chase and of the suite's unbinding assertion
   (10 seeds, `step0/item1-suite-after.txt`).
2. **Which Xcode a gate ran on** (0651508). `gates.log`'s start line of
   `apps`, `new-check`, `mac-shell-tests` and every `matrix-*` gate names
   `xcodebuild -version`'s two words before `bound=`
   (`xcode=27.3/27C47`); a tier's first line names the run's Xcode and its
   last line ends ` xcode-changed=<start>-><end>` when the version at its end
   is another; the weekly run logs the same. `scripts/check-tier-test.sh`
   has the case with a stand-in `xcodebuild` (`GL_XCODEBUILD`) that a gate
   rewrites: 278 checks on the head (`step0/item2-head.txt`); the start's
   scripts fail it (`step0/item2-start.txt`, its first line the scratch
   tree's missing `origin`).
3. **A store table of code made under the JIT's flags** (ab1f255), in a
   test (no new way into `kajo aot`'s options):
   `theStoreTableOfTheCompileThreadsShapesNamesEveryStore` lowers a caller
   with an inlined `store_ivar` body and the `at:put:` form, its facts as
   the compile thread writes them, by the object front with the store table
   on. With the JIT's flags every store has its row and every heap store is
   a `stlr` (12 heap stores against 8 with the plain flags). The broken
   variant is a twin, `LOWER_BROKEN_FORM_PLAIN_STORE` (bit 32, the first
   flag of this part): the existing `LOWER_BROKEN_PLAIN_STORE` does not
   reach those two stores; with the twin the check names 4 plain heap
   stores in the caller's functions.
4. **`k_special_send`'s frame: not built.** The candidate split the function
   in two (the kind test, then a tail call of a `k_special_send_go` with the
   send), and both halves lost their frame (no `stp`/`ldp`;
   `step0/item4/after-dispatch.s`, `after-go.s`). One release `kajo`, the
   lowering library before and after, five launches an arm rotated
   (`step0/item4/ab-1.txt`, `ab-1-read.txt`): part 2's special-send micro
   kernel `m` ran 0.9995 of the worker instructions (the bar asks 0.98: its
   special sends are at sites with an inlined callee, which keep the send in
   the method), and the kernel's 268 tests 1.0054 of the wall clock and
   1.0075 of the CPU. Not built by the brief's clause; the patch is kept
   (`step0/item4/split.diff`).

### Step 1: the price of one call

Micro kernels in Smalltalk, one thing an iteration, ten million iterations
and their base (`step1/src/`); one release `kajo` of the start's code
(`step1/kajo-start-code`, the lowering `step1/lib-start.dylib`), five
launches an arm rotated, interpreted (`--jit off`) and under `--jit hot`
with today's defaults (`step1/micro-1.txt`). The `value` on a block with no
code has a kernel of its own: 64 methods each looping 1000 times over a
block of its own, each called 60 times, with `KAJO_JIT_TICKS=1` and
`KAJO_JIT_CALLS=65535` so that the loops are compiled at once and no block
is ever asked for (3.71 million of its 3.84 million `value`s went to the VM
and ended interpreted, read with the tally), against the same loops with
no value (`step1/value-1.txt`). Its literal block is made every iteration,
so the closure kernel's price is taken off. Every checksum is the
interpreter's. Medians over the base, per iteration (`step1/price.py`,
`price-1.txt`):

| kernel | interpreted instr | cycles | hot instr | cycles |
|---|---:|---:|---:|---:|
| `byteAt:` (132) | 346 | 52.9 | 453 | 67.7 |
| `slotAt:` (117) | 261 | 30.7 | 369 | 48.6 |
| `scalarAt:` (124) | 340 | 46.6 | 447 | 63.4 |
| `byteSize` (133) | 318 | 50.7 | 426 | 61.5 |
| `bitAnd:` (54) | 270 | 38.2 | 373 | 50.8 |
| `identityHash` (19) | 193 | 25.4 | 303 | 38.2 |
| `class` (`class_of`) | 85 | 40.9 | 240 | 34.0 |
| a closure made, not called | 243 | 32.7 | 406 | 57.6 |
| `basicNew` (4) | 344 | 47.1 | 446 | 62.5 |
| `value` on a block with no code | 243 | 44.5 | 927 | 160.8 |
| `value` on a block with code | | | 184 | 26.8 |

Under the hot JIT every one of them costs more than interpreted: the
primitive helper's way and VT_EXEC's are dearer than the interpreter's own
send of the same primitive. Each price times its count on the kernel's 268
tests (`look/k-tally.err`) against the row's whole. The whole is an
estimate: the worker's CPU (4.50 s of the process's, `step0/item4/ab-1.txt`,
less the compile thread's 1.13 s of the look) at 3.1 GHz (the `m` kernel's
cycles over its CPU), about 10 450 million cycles; the ceilings are
"at most", since a form still pays the send and its own work:

| step | calls on K | ceiling |
|---|---:|---:|
| 2: `byteAt:` | 5.71 M | 3.7 % |
| 2: `slotAt:` | 4.60 M | 2.1 % |
| 2: `scalarAt:`, `scalarSizeAt:` | 2.31 M | 1.4 % (one-byte scalars only) |
| 2: `byteSize` | 0.67 M | 0.39 % |
| 2: `bitAnd:` | 0.59 M | 0.29 % |
| 2: `identityHash` | 0.14 M | 0.05 % |
| 3: `class_of` | 2.92 M | 0.95 % |
| 3: the hot pc after `push_closure`, `push_new_array` | 8.28 M | under 2.7 % (the call's whole price; the continuation is part of it) |
| 4: `value` on a block with no code | 0.67 M | 0.86 % |
| (not this part) `basicNew`, `basicNew:` | 2.03 M | 1.2 % |

No step is under half a percent, so none is ruled out. Three forms of step
2 are each under it (`byteSize`, `bitAnd:`, `identityHash`); they are the
brief's set and cost a few lines each, so they are built and said. Whether
the send around a primitive costs more than the helper (the second
candidate's condition) is read after step 2, from what a form leaves of
its kernel's price.

### Step 2: the forms' tables, before the code

Each form is in the primitive method's activation function under
`LOWER_PRIM_FORMS` (bit 33), for a method whose primitive is the form's and
whose argument count is the primitive's own (a method of another count has
no form: the VM's primitive fails it). Every check that does not hold
tail-calls `k_prim` with the words the activation hands it today, so the
VM's `primitiveSend` decides every case a form does not take. A form that
answers stores its value in the receiver's slot (the slot the VM's
`primitiveSend` writes, which a cold continuation loads), bumps its own
word of the worker, and goes on at the caller's resume point as `k_prim`'s
"go on" does (the resume table's entry for the send's resume index, the
caller's fp and hdr, the value as the top operand). No form allocates,
stores into the heap, stops or calls anything. A bound is checked on the
tagged argument before any arithmetic on it.

`byteAt:` (132, `Strings.swift`, `stringPrimitive`):

| the VM checks, in order | the form |
|---|---|
| one argument | the method's argc is 1, at the lowering |
| the receiver an object | the tag mask's bits 0 |
| the receiver bytes (`isBytes`) | the header's bytes bit |
| the argument a SmallInteger | its tag bit |
| `i >= 1` | the tagged argument at least 3 (signed) |
| `i <= count(of:)`, a long byte object's count from its back reference | the count field below `HDR_LONG_BYTES_FROM` (a long object is the VM's), then the tagged argument at most 2 × count + 1 |
| the byte `loadByte(r, i - 1)`: the state word, then the byte | the state word loaded for this read, the byte at heap + state + 8 + i - 1, tagged |

`slotAt:` (117, `KernelPrimitives.swift`):

| the VM checks, in order | the form |
|---|---|
| one argument | argc 1 at the lowering |
| the receiver an object | the tag mask's bits 0 |
| not bytes | the bytes bit clear |
| the argument a SmallInteger | its tag bit |
| `1 <= i <= count(of:)` (a pointer object's count is the field's) | the tagged argument from 3 to 2 × count + 1 |
| the slot (`load`: the state word, then the slot) | the barrier word first (below), then the state word loaded for this read and the slot |
| `keepAliveRead`: when the barrier word is not 0, the out-of-line weak read barrier | the barrier word (the flag line's word `FLAG_BARRIER_WORD`) not 0: `k_prim`, so the VM reads with its barrier. Tested before the load, as the `at:put:` form tests it before its store: no poll lies between the test and the load, and a marking cycle's barrier-on round waits for every worker's acknowledgement at a poll before any stack is scanned, so a value read before this worker acknowledged is on its stack when the stacks are scanned |

`byteSize` (133): one argument fewer (argc 0); the receiver an object; bytes;
the count (a long object's from its back reference). The form: the tag
mask, the bytes bit, the count field below the sentinel, the count tagged.

`bitAnd:` (54, `objectModelPrimitive`, `integerArith`): argc 1; the receiver
a SmallInteger or a LargeInteger; two SmallIntegers answer `x & y`; a
LargeInteger on either side builds `BigInt`s and may allocate; anything
else fails. The form: both tag bits (one test of `r & a & 1`), the answer
`r & a` (two tagged SmallIntegers and-ed are the tagged and).

`identityHash` (19, `primIdentityHash`): argc 0; a SmallInteger answers
itself, anything else its entry index (`raw >> 4`) as a SmallInteger, an
immediate included. The form: the same two cases, all its own; it has no
way to `k_prim`.

`scalarAt:` (124) and `scalarSizeAt:` (136, one case of `stringPrimitive`,
with `decodeScalar`):

| the VM checks, in order | the form |
|---|---|
| one argument | argc 1 at the lowering |
| `isText`: an object whose class index is String's or Symbol's, with the bytes bit | the tag mask, the header's class field equal to `CLS_STRING` or `CLS_SYMBOL`, the bytes bit |
| the argument a SmallInteger | its tag bit |
| `decodeScalar(count, i - 1)`: `0 <= i - 1 < count` | the count field below the sentinel (a long object is the VM's), the tagged argument from 3 to 2 × count + 1 |
| the first byte below 0x80 answers it (one byte); anything else decodes a longer scalar or fails | the byte read as `byteAt:`'s; below 0x80 answers, anything else `k_prim` |
| 124: `Character(scalar)`; 136: the length | 124: the byte << 4 \| `CHAR_TAG` (`Oop(character:)`); 136: SmallInteger 1 |

The broken variants, each a flag the tests set: `LOWER_BROKEN_PRIM_NO_BOUNDS`
(bit 35: the upper bound left out), `LOWER_BROKEN_PRIM_NO_LONG` (bit 36: the
long-object test left out) and `LOWER_BROKEN_PRIM_NO_BARRIER` (bit 37:
`slotAt:` with the barrier word ignored).

### Step 3: the class table's writers, before the code

`class_of` reads `gc.pointee.classTable[i]` (`ObjectMemory.classOop`,
`ObjectMemory/Roots.swift:71`), a `RawArray` in the collector's state whose
storage `append` reallocates (`ObjectMemory/RawArray.swift:19-31`). Every
writer of the table's storage, read at 160d96c:

| writer | file and line | when |
|---|---|---|
| `registerClass` (append, may reallocate) | `ObjectMemory/Roots.swift:53-59` | the image build and load (`Loader/Image.swift:69, 309-310, 714-715`), before any VM; the define primitive (145, `defineClass`, `ObjectModel/LiveClasses.swift:282-283`), in its stop (`inStop`, `LiveClasses.swift:94-103`) |
| `unregisterLastClasses` (pop) | `Roots.swift:64-69` | the define primitive when the heap fills, `LiveClasses.swift:291`, in its stop |
| `setClassOop` | `Roots.swift:75-78` | the loader (`Image.swift:82-83, 313-314, 717-718`), before any VM; the define primitive (`LiveClasses.swift:285, 295`) and primitive 163 (`freeObsoleteClasses`, `LiveClasses.swift:812, 819`), each in its stop |
| `makeClassHole` | `Roots.swift:91-95` | the define primitive (`LiveClasses.swift:288-289`) and primitive 163 (`LiveClasses.swift:823-824`), in their stops |
| `becomeForward`'s rewrite of every entry | `ObjectMemory/Become.swift:94-96` | the redefine primitive (146, `LiveClasses.swift:635`) and the seam `VM.forwardMethods` (`Workers/VM.swift:737`), each in a stop (`stopWorld`) |
| the snapshot loader's append | `ObjectMemory/Snapshot.swift:289` | loading an image, before any VM |
| `free` | `ObjectMemory/ObjectMemory.swift:564` | the object memory's end, after the VM's |

Every writer runs before the VM, after it, or in a stop. A worker runs
compiled code only outside a stop, and no poll lies between the form's
loads, so it reads the storage's address and the entry in one stretch no
writer can split. The form is built: the worker reaches the storage through
the object memory's shared state (`Worker.interp.om.shared`, then
`MemoryShared.gc`, then `CollectorState.classTable`'s storage pointer), three
layout constants and no new word of the worker; the address is loaded again
at every `class_of`, never kept.

Primitive 118 (`classAt:`, 0.46 million calls on K, about 0.2 percent by
step 1's arithmetic) could take the same words. It is not built: it is a
primitive form, and adding it to `LOWER_PRIM_FORMS` after that switch was
measured would change the rule's arm P.

### Step 2: the forms, as built and measured

Built in 160d96c (the lowering's `F::prim_form`; the worker's last field
`Worker.part3`; interface version 7, facts version 5). Two readings of the
tables changed in the code, both said here: `byteAt:`, `scalarAt:` and
`scalarSizeAt:` make no long-object test, since a long byte object's count
field (the sentinel) is never more than its length and an index within the
field is in bounds either way (AGENTS.md, "A sentinel in the count field is
free only when the field is never more than the truth"); only `byteSize`,
which answers the count, tests it. The broken variant
`LOWER_BROKEN_PRIM_NO_LONG` is therefore `byteSize`'s.

Tests (`PrimFormsTests`, 9 tests; `step2/tests-3.txt`): 825 cases over the
seven primitives (ASCII and multibyte text, a Symbol, a ByteArray, a long
ByteArray past the sentinel, an Array, a ByteArray made read-only, nil,
SmallIntegers, a Character; indexes 0 to 11, -1, the sentinel and one past
it, the extreme SmallIntegers, nil and a Character): every compiled answer
the interpreter's, each form answered (132: 37, 117: 4, 133: 5, 54: 6, 19:
11, 124 and 136: 10 each) and the helper called for exactly the cases the
tables leave (150, 183, 6, 49, 0, 177, 177), counted by a Swift predicate
written from the tables. With the forms off every case calls the VM. The
broken variants: no upper bound (`byteAt:`, `scalarAt:`, `scalarSizeAt:` past
the end answer bytes beyond the object: 72 wrong answers; for `slotAt:` it
reads a word that is no reference and traps, by hand with
`KAJO_PRIM_FORMS_BROKEN=slotat`: "KajoVM/ObjectMemory.swift:241: Assertion
failed", `step2/broken-slotat-byhand.txt`); no long-object test (`byteSize`
answers 16 777 208 for a ByteArray of 16 777 224); `slotAt:` with the barrier
word ignored, beside marking (below). `slotAt:` beside marking, the marking
suite's keep-alive test with its program compiled: with the barrier word set
the form leaves for the VM (`formSlotAt=0 helper117=1`) and the weak
referent stays alive; the broken variant reads it itself (`formSlotAt=1`) and
the final mark reports it missed (`missed=1`). `slotAt:` on an Array the
relocator holds RELOCATING after its copy: its 200 slots read through the
form (`formSlotAt=200`), each the interpreter's. Not held: a *byte* object
relocated under a form (the relocation tests' sparse cycle makes Arrays;
the read is the same state-word read). An interface 6 module is refused.

Measured on a release `kajo` of 160d96c (`step2/bin/`), the forms off (P0)
and on (P1), the switches otherwise at today's defaults, five launches an
arm rotated (`step2/kt-1.txt`, `kt-1-read.txt`; images by this `kajo`,
`step2/img/`):

| row | wall P1/P0 | CPU P1/P0 | P0's spread (wall, CPU) |
|---|---:|---:|---:|
| the kernel's 268 tests | 0.9348 | 0.9513 | 0.016, 0.013 |
| the development tests | 0.9705 | 0.9476 | 0.011, 0.021 |

The calls into the VM by the tally (one launch an arm, `step2/tally-*.err`,
`tally-read.txt`): on K 33.7 million before and 19.6 million after (the
primitive helper 19.6 to 5.6, VT_EXEC 12.1, VT_SPECIAL 2.1 and 2.0); on T 48.5
to 27.7 (the helper 29.3 to 8.2). The forms answered 13.9 million calls on K
and 21.2 million on T; the seven primitives' helper calls fell from 13.1
million to 0.17 million on K (what is left: calls before a primitive method
was compiled, and the cases the tables leave, most of them multibyte text).

The micro kernels (`step2/micro-1.txt`, five launches an arm; instructions
and cycles an iteration over the base): `byteAt:` 455 and 68.0 without the
forms, 142.5 and 16.8 with them; `slotAt:` 369 to 145; `scalarAt:` 448 to 152;
`byteSize` 427 to 127; `bitAnd:` 374 to 105; `identityHash` 301 to 118. The
counters' price (the same with a scratch lowering that bumps no word,
`step2/noctr.diff`, never committed): `byteAt:` 5.9 instructions and 1.2
cycles a call, `slotAt:` 3.0, the others within the launches' noise (0 or
less).

The second candidate (the forms at an inlined site) is not built: the
condition was the send around the primitive costing more than the helper,
and with the forms what is left of a call (the send, the activation and the
form, 105 to 152 instructions) is less than what the forms removed (the
helper's part, 183 to 313).

### Step 3: the exec forms, as built and measured

Built in 3ee443b: `class_of` in compiled code under `LOWER_EXEC_FORMS` (bit
34; `KAJO_JIT_EXEC_FORMS`), the class table reached by three layout
constants (`W_OM_SHARED`, `SHARED_GC`, `GC_CLASS_TABLE`, the last with
`RawArray.storageOffset`) and no new word of the worker; the pc after
`push_closure` and `push_new_array` a hot pc under the same flag (`plan_sets`).
Interface version 8, facts version 6 (the second move of each in this part:
step 2's and step 3's constants each moved them once). Primitive 118 is not
built (above). No broken variant of `class_of` is built: the form has no
check to leave out but the class index's, which is the send probe's own
code (`classof`); the test that would fail on the start is the counter's.

Tests (`ExecFormsTests`, 6 tests, `step3/tests-3.txt`): `class_of` on a
SmallInteger, a SmallFloat, a Character, nil, true, a String, an Array, a
class and a metaclass answers as interpreted, the form answered all nine and
VT_EXEC ran no `class_of`; the class table grown by a thousand classes in a
stop (its storage reallocated) between two reads, both answers the same; a
closure loop's answers with the hot pc; an interface 7 module refused; the
layout hash covers the three constants. The lowering's unit test
`the_exec_forms_make_a_hot_pc_and_answer_class_of` reads the hot function
after `push_closure` (one more function, `kn_R0_2`, with the flag only):
that a loop goes on in it after the first iteration is read in the code,
not counted.

Measured on a release `kajo` of 3ee443b (`step3/bin/`), the primitive forms
on in both arms, the exec forms off (P) and on (PE), five launches an arm
rotated (`step3/ab-1.txt`, `ab-1-read.txt`):

| row | wall PE/P | CPU PE/P | code bytes PE/P |
|---|---:|---:|---:|
| the kernel's 268 tests | 0.9869 | 0.9903 | 1.0228 |
| the development tests | 0.9958 | 0.9976 | 1.0157 |
| `class` micro kernel | 0.4956 | 0.5005 | instructions 0.2276 |
| a closure made, not called | 1.0099 | 1.0099 | instructions 0.9763 |

On K the arms' own spreads (P: wall 0.017, CPU 0.020) are wider than the
gain; on T the difference is inside them. The closure kernel saves 10.9
instructions an iteration with the hot pc (the cold function's jump table
and the operands' reloads) at no gain in its time. The tally (one launch an
arm, `step3/tally-read.txt`): on K VT_EXEC's calls 12.1 to 9.0 million
(`class_of` 3.0 million to none; `push_closure` 7.0 and `push_new_array` 1.2
million stay: allocation is the next part's), all calls into the VM 19.7 to
16.4 million; on T 17.0 to 12.8 million and 27.5 to 23.3 million. The
compiled code grows 2.3 percent on K and 1.6 percent on T (the hot
functions after the VM's instructions), which is kept: the rule's
candidates carry it.

### Step 4: a method's blocks compiled with it, as built and measured

The model first (5e15ea8, `docs/models/native-tier.md`, "Part 3 of inlined
sends, step 4"): part 3a's N, the second group of a batch, is a member no
worker asked for; the configuration switch `blockAdded` lets it be added at
the method's facts' read and die before its publication, and the rule
`addedHasSlot` gives it a request's slot. `blockAddedAndForward`: 29 934
states, no violation (11 065 under sequential consistency); the rule off
finds claim 4. So an added block takes exactly a request's slot and needs
no other rule.

Built in 883311d: with `NativeJitConfig.blocksWithMethod`
(`KAJO_JIT_BLOCKS`) `compileBatch` adds, inside the facts' participation,
every block method of a method's literal frame, and theirs, that is not
bound and not already in the batch, each with a slot taken with
`takeRequestSlot` and published as a request is (`publishCompiled` reads the
slot again inside its participation). The broken variant
`jitBlocksAddedRaw` (a row in `SwitchTableTests`) keeps the raw oop. The
counter `jitBlocksAdded` is on the run line. A slot taken here can grow the
weak list's array under `requestLock` on the compile thread (`take`
appends past the reserved room); workers never do.

Tests (`BlocksWithMethodTests`, 4 tests, `step4/tests-2.txt`): a method
asked for binds its two blocks (one inside the other) with it, and the
loop's 100 `value:`s on the outer block run compiled (0 VT_SPECIAL calls of
`value:` against 100 with the switch off); the method forwarded while its
batch is lowered and a collection after it: both blocks are dropped as dead
(`dead=2`, the method's own request dropped by the comparison, nothing
published, the verifier silent); with `jitBlocksAddedRaw` the publication
reads the freed entries and the verifier reports two. (A replaced method's
copy shares its blocks, so the forward is what makes them die.) The random
programs under the hot JIT with the three switches on
(`randomProgramsAgreeWithTheirModelUnderTheHotJitPart3`, 8 configurations
of 10 seeds, tallies of their own; `step4/random-1.txt`): every answer the
model's, 140 to 182 blocks added a configuration; the programs send none of
the primitives with a form and no `class`, so the forms' words stay 0 there.

Measured on a release `kajo` of 883311d (`step4/bin/`), the primitive and
exec forms on in both arms, the blocks off (PE) and on (PEB), five launches
an arm (`step4/ab-1.txt`, `ab-1-read.txt`): K wall 0.9857, CPU 0.9879, code
bytes 1.0259; T 0.9958, 0.9990, 1.0155. The `value`s that ended interpreted
(the tally's `value*` entries' nil outcome, one launch an arm,
`step4/tally-read.txt`): on K 657 416 to 485 919, on T 749 659 to 343 555,
with 79 and 95 blocks added. Not all go: a block whose method was never
asked for, or is asked for after the block ran its first `value`s, still
runs interpreted until it is asked for itself.

### The default: the rule

The rule is `~/kajo-scratch/inlining/v3/rule.txt` (sha256
363ff5bc2c79380339153d1ff5d17254d3fc0c83bce056367e09722f6b0c884f, the same as
`rule-hash.txt` at the run, `rule/rule-hash-at-run.txt`; no word changed).
H is the release `kajo` of 883311d with its lowering (step 4's build,
`rule/H/`; every commit after it before the defaults' is the doc); S the same
of 61b21e9 from its exported tree (`rule/S-tree/`). Each made its own images
(`rule/images.sh`; C1x is part 2b's `sends10`, C2x and C3x `st-ivars` and
`st-closures` with their repetitions times ten, `rule/src/`: 3.1, 4.5 and 7.1
s, so no factor more was needed). The launcher and the reader
(`rule/run.py`, `read.py`) were written for this rule, the launcher from part
2b's, the reader new in its code; their hashes and the arms that run, with
the reason none was left out, were noted at 07:31:33 before the first launch
(`rule/launcher-reader-time.txt`). Every row was tried once in every arm and
the interpreter's answers read first (`rule/ref.txt`: 120 launches, every one
rc 0, every K and T launch 268 and 367 tests passed); the block ran with
nothing of Kajo beside it (`rule/run1.txt`, 810 launches, 15 rows of 54), and
`rule/read.txt` is its reading.

| row | q | bound | P/T | PE/T | PEB/T | PEB/start | T/start |
|---|---|---:|---:|---:|---:|---:|---:|
| K | wall | 0.0150 | 0.9400 | 0.9284 | 0.9094 | 0.9108 | 1.0015 |
| K | CPU | 0.0150 | 0.9514 | 0.9409 | 0.9372 | 0.9387 | 1.0016 |
| T | wall | 0.0150 | 0.9690 | 0.9607 | 0.9570 | 0.9599 | 1.0031 |
| T | CPU | 0.0150 | 0.9440 | 0.9344 | 0.9265 | 0.9338 | 1.0079 |
| C1x | wall | 0.0150 | 0.9984 | 0.9990 | 1.0002 | 1.0016 | 1.0014 |
| C2x | wall | 0.0150 | 0.9997 | 1.0008 | 1.0003 | 0.9986 | 0.9983 |
| C3x | wall | 0.0150 | 1.0017 | 1.0023 | 0.9992 | 1.0001 | 1.0009 |

(The CPU of C1x to C3x reads as their wall within 0.0002; `read.txt` has both
and the micro kernels, which are reported in no clause: `byteAt:` 0.470 of
the twins under every candidate, `class` 1.004 under P and 0.482 under PE,
a closure kernel 0.975 under PE.)

- P: P1 YES (K wall 0.9400 and CPU 0.9514, T 0.9690 and 0.9440, each past
  1 - 0.015 with the other not above 1 + 0.015); P2 YES (C1x, C2x and C3x are
  controls: no primitive form answered there, and none is over anyway); P3
  YES; P4 YES (13.9 million answers on K, 21.1 million on T); P5 YES (0.9985,
  1.0027); P6 YES. Passes.
- PE: P1 YES (0.9284, 0.9409; 0.9607, 0.9344); P2 YES (the same controls);
  P3 YES; P4 YES (`class_of` answered 3.0 and 4.3 million times); P5 YES;
  P6 YES. Passes.
- PEB: P1 YES (0.9094, 0.9372; 0.9570, 0.9265); P2 YES (controls: no block
  was added on C1x to C3x, whose methods were compiled before a block ran
  or have none that is not inlined); P3 YES; P4 YES (80 and 94 blocks added);
  P5 YES (0.9928, 0.9904); P6 YES. Passes.
- The default: all three pass; PEB has the lowest median wall clock on K,
  and neither P nor PE is within the bound of it on K (PE/PEB 1.021 in the
  wall clock). **The default the rule names is PEB: the primitive forms, the
  exec forms and the blocks compiled with their method on.**
- Near: none. Every bound is the floor 0.015 on the clause rows (range/2 at
  most 0.0125), so every cost clause could have read NO.
- The twins against the start (the part with its switches off): every row
  inside its bound, the highest T CPU 1.0079 against 1.015.

The defaults' commit (febf057): `primFormsByDefault`, `execFormsByDefault`
and `blocksWithMethodByDefault` are true; the three default tests read it;
`jit-default` asks each summary for the three switches on and answering
(the primitive forms answered, `class_of` answered, blocks added; three
cases more in `scripts/check-tier-test.sh`, 281 checks, which fail on the
previous check, `runs/check-tier-test-defaults-on-old-lib.txt`). Every test
bundle passed on the flipped defaults before the commit
(`runs/bundles-defaults/`: 741 + 252 + 43 tests and the random and resume
shards). That commit's release `kajo`, launched once on K with no switch set
(only `KAJO_LOWER_LIB` naming the lowering beside the checkout,
`runs/flipped/k.err`): 268 of 268 passed, `jitPrimForms=1 jitExecForms=1
jitBlocks=1`, 13.6 million primitive answers, 2.9 million `class_of`, 81
blocks added.

### Measured and checked on the final code commit (febf057)

- **`interpret` and the hot path** (`disasm/final/list.txt`, the start's
  tree against febf057's, `-enable-testing` release builds): 430 functions
  compared, 429 the same, `interpret` among them (1543 lines). The one that
  differs is the specialized `Interpreter.init(image:)`: the worker is 1408
  bytes where it was 1280 (one more 128-byte line) and four 16-byte stores
  of zeros more (`disasm/init-S-tree.s`, `init-kajo.s`), `Worker.part3`, the
  worker's new last field. Three functions are the start's only: three
  specializations of `Array<NativeReqDep>`'s growth, which the compiler
  emitted into `Interpreter.o` at the start and elsewhere now (part 1b's
  dependencies' array; no code of this part touches it).
- **`kajo aot`'s objects** (`runs/aot/aot-cmp.txt`, the kernel image built by
  S, the three configurations of `native-check`): febf057's against the
  start's differ in 3.7, 12.6 and 12.3 million bytes. The interface
  version, the layout hash and the facts' version moved, and with the
  version every method's hash, which orders the groups, so every function
  lies elsewhere. A scratch build of febf057 with only the two versions and
  the fourteen new constants put back (`runs/aot/hprime.diff`, never
  committed; the lowering reads the new constants as 0) writes the start's
  objects byte for byte in all three configurations (0 bytes differing): no
  code under the flags `kajo aot` sets changed. `scripts/native-sends.txt`
  and `native-cc`'s ceiling are unchanged.
- **Versions**: the interface 6 to 7 (step 2) to 8 (step 3), the facts 4 to 5
  to 6; an interface 6 and an interface 7 module are each refused by a test.
- **The model**: `just model-check` 98 tests in five runs, rc 0
  (`gates/model-check.txt`, 08:37, after febf057's 08:19); 96 before, the
  two of `TheAddedBlockClaimsHold`.
- **The lowering's unit tests**: 34 of 34 (`gates/lower-test.txt`, 08:36; 33
  before: `the_exec_forms_make_a_hot_pc_and_answer_class_of`).
- **The A/B with the switches at their defaults** (`ab-control/` the start
  against itself from a local clone at 61b21e9, `ab-head/` the start against
  febf057's tree; `ab-control/run.log`, 08:21 to 08:36). The head's loop
  moved from 0 to 32 mod 64 (`interpret` at 0x10003f2e0 against
  0x10003f240: 160 bytes of code before it); the control's two sides are both
  at 0. Interpreted at 1 worker: the control 0.990 to 1.005, the head 0.997
  to 1.006 (`st-closures` 1.006, past by 0.001 at instructions 1.000, the
  kernel known to move with where the code lies); at 8 workers the control
  0.980 to 1.055, the head 0.995 to 1.031. Under `--jit hot` at 1 worker the
  control 0.978 to 1.017, the head 0.979 to 1.005; at 8 workers the control
  0.962 to 1.120, the head 0.961 to 1.077. No row past its control but the
  one said.

### The rule's second block, and the defaults it names

After the defaults' commit `just ios-check` (Xcode's compiler under strict
memory safety) found two expressions to mark `unsafe` that PATH's toolchain
had passed (the run line's report function's call with the VM's pointer;
`RawArray.storageOffset`); 760bf9c marks them, and both toolchains build
them clean (`gates/ios-check-2.txt`, `gates/clean-build-path.txt`). Its
release `kajo`'s text is the same length as febf057's and differs in 431
bytes of the report function, whose instructions moved (`runs/fixcmp/`).
That is code that changed after the block, so by the rule the block ran
again, with the rule, the launcher and the reader unchanged (their hashes the
same), on a release `kajo` of 760bf9c as H (`rule/H/`; the first block's H is
kept in `rule/H-883311d/` with its images; H's images made again by it;
`images.sh` takes `SIDES` now, an image script, neither the launcher nor the
reader). 760bf9c is after the first defaults' commit; every arm spells its
three switches out, so the defaults in the binary decide nothing in the
block. The block ran 08:54 to about 09:20 (`rule/run2.txt`, 810 launches)
and `rule/read2.txt` is its reading. Both blocks are kept.

| row | q | bound | P/T | PE/T | PEB/T | PEB/start | T/start |
|---|---|---:|---:|---:|---:|---:|---:|
| K | wall | 0.0150 | 0.9340 | 0.9282 | 0.9162 | 0.9213 | 1.0055 |
| K | CPU | 0.0150 | 0.9443 | 0.9472 | 0.9407 | 0.9413 | 1.0007 |
| T | wall | 0.0150 | 0.9681 | 0.9605 | 0.9576 | 0.9613 | 1.0039 |
| T | CPU | 0.0164 | 0.9349 | 0.9309 | 0.9245 | 0.9315 | 1.0075 |
| C1x | wall | 0.0150 | 1.0010 | 0.9984 | 1.0007 | 1.0010 | 1.0003 |
| C2x | wall | 0.0150 | 1.0018 | 0.9998 | 1.0010 | 1.0004 | 0.9994 |
| C3x | wall | 0.0150 | 0.9989 | 0.9982 | 0.9984 | 0.9988 | 1.0004 |

Every clause reads YES for each of P, PE and PEB again (P4: 13.9 and 21.1
million primitive answers, 3.0 and 4.3 million `class_of`, 80 and 94 blocks;
P5 at most 1.0071; every launch right), no clause is near, and every bound
is the floor or range/2 (at most 0.0164), so every cost clause could have
read NO. PEB has the lowest median wall clock on K, and PE is within the
bound of it on K and on T in both quantities (K wall 0.9282 against 0.9162,
1.0131 against a bound of 0.015; K CPU 1.0069; T 1.0030 and 1.0069), so
**the default the rule names is PE: the primitive forms and the exec forms
on, the blocks off**. In the first block PE was 1.021 of PEB in K's wall
clock, outside the bound; the blocks' own gain is about one percent of K
(step 4's own before and after: 0.986), at the bound's edge, and the two
blocks fall on either side of it. The rule decides on the block on the
last code commit, which is the second.

The second defaults' commit (6885bbd, the final code commit):
`blocksWithMethodByDefault` is false again, its test reads it, and
`jit-default` no longer asks for blocks added (280 checks in
`scripts/check-tier-test.sh`). The native suites passed on it (130 + 8 tests,
`runs/defaults2-tests.txt`). Its release `kajo` launched once on K with no
switch set (`runs/final/k.err`): 268 of 268, `jitPrimForms=1 jitExecForms=1
jitBlocks=0`, 14.0 million primitive answers, 3.0 million `class_of`. The
`kajo aot` comparison done again on 6885bbd (`runs/aot/aot-cmp-2.txt`, the
scratch build with the versions and the new constants put back,
`Hprime2-tree`): 0 bytes differ from the start's in all three
configurations.

### By hand on the final code commit (6885bbd, 09:23:57)

Each file's time beside the commit's (`gates/`; the first runs on febf057
are kept in `gates/first-febf057/`):

- the disassembly diff (09:25 to 09:27, `disasm/final2/list.txt`): 430
  functions compared, 429 the same, `interpret` among them; the specialized
  `Interpreter.init(image:)` differs as on febf057 (the worker 1408 bytes,
  `Worker.part3` zeroed), and the same three `Array<NativeReqDep>`
  specializations are the start's only;
- `native-late` rc 0 (09:28), `native-memory` rc 0 (09:30);
- `just seeded` ok in 258 s (09:34);
- `just ios-check` 0 warnings (09:35); `just apps` rc 0 (09:38: macOS and
  iOS 0 warnings, the Kajo app's default `engine=jit-hot`, the tests mode
  under `jit=hot` 272 tests, 0 failed, 478 methods lowered);
- the new and changed suites under ThreadSanitizer beside twelve loops
  (09:38 to 09:47, `gates/tsan-new.txt`): 53 tests in 8 suites passed, 0
  reports, 12 of 12 loops alive, no margin past half its bound;
- the same suites in a release build (09:49, `gates/release-new.txt`): 41
  tests in 5 suites;
- the Linux VM pieces (09:49 to 10:14, `gates/linux.txt`): `vm-tests` and
  `vm-tests-load` 756 tests each, 0 failed, 0 sanitizer reports, two rows
  skipped (the new store-table test has its row) and one finding as before,
  12 of 12 loops alive; the build's 39 KajoVM warnings are all "no unsafe
  operations occur within 'unsafe' expression" in `Headless.swift`, which
  this part does not touch;
- `scripts/lower-build.sh test` 34 of 34 and `just model-check` 98 tests ran
  at 08:36 and 08:37 on febf057 (`gates/lower-test.txt`, `model-check.txt`):
  neither `lower/` nor `models/` changed after it, and the tier runs both;
- the `kajo aot` comparison on 6885bbd (`runs/aot/aot-cmp-2.txt`, above).

### The tier

`just check` on 2022328 (code 6885bbd; the commits after it are this doc
only), core tier, 25 gates: `failed=1` in 10 125 s (`check/gates.log`, last
line `2026-12-15 13:03:03 2022328 check-tier done core failed=1 10125s`),
every gate `leftover=0`. The one failure is `matrix-iphone`, 66 s, at the
iOS shell's build as in part 2b's tier: "Unable to find a device matching the
provided destination specifier", the CoreDevice plug-in failing to load
(`check/matrix-iphone.txt`); Xcode's device components are not installed.
The tier's first line and every Xcode gate's start line say
`xcode=27.3/27C47`, and its last line names no change. Not run again.
Against part 2b's tier (10 957 s): `tsan-load` 3564 s against 4094 (the
inlining suite under `collectEveryAllocation` no longer chases its seeds),
`arc-check` 59 against 146 and `seeded` 44 against 258 (warm builds: part 2b's
were cold), `linux` 1618 against 1546; every other gate within 30 s. Test
counts: the VM shard 741 in 35 suites, the compiler shard 252, the tools phase
43, the random 14, the resume 2; `test-release` 741; Linux 756 a piece;
`lower-test` 34 of 34; the fuzzers 2.01, 3.16, 0.74 and 1.90 million runs. No
sanitizer report. Margins (`check/margins.md`): no THIN and no PAST row. The
Mac matrix: 159 rows, the `scenarios` rows missed 12 frames in 3 rows (part
2b's 10 in 3), the `hog` rows (no budget) 3579 as always, no fallback.
`just arc-check` prints the loop at 32 mod 64 in its `-enable-testing` build
and at 8 mod 64 in the product's form, and finds 162 of 162 names.

### What the next part should know

- What compiled code still asks of the VM on K with the defaults (P and E
  on, step 3's tally line): about 16.4 million calls, of which VT_EXEC's
  `push_closure` 7.0 million and `push_new_array` 1.2 million, the primitive
  helper 5.6 million (`basicNew:` 1.1, `encode:at:` 1.0, `basicNew` 0.9,
  `sameBytesAs:` 0.65, `classAt:` 0.5 among them), and VT_SPECIAL 1.9 million.
  Allocation in compiled code is the largest single item left.
- The pc after `push_closure` is a hot pc under the exec forms already, so a
  closure made in compiled code goes on in straight code.
- The blocks compiled with their method are built and off by default: the
  second block read them within the bound of the forms alone. They remove
  about a quarter to a half of the `value`s that end interpreted.

## The main session's check of part 3

2026-12-15, under a rule written before the agent started
(`~/kajo-scratch/inlining/v3/verify/rule.txt`, with its time). The files
are under `~/kajo-scratch/inlining/v3/verify/`.

- **The forms beside the VM's primitives.** `F::prim_form` read whole
  beside primitives 132, 133, 124 and 136 (`ObjectModel/Strings.swift`),
  117 (`ObjectModel/KernelPrimitives.swift`), 19
  (`Interpreter/Primitives.swift`) and `integerArith` for 54, with
  `count(of:)`, `loadByte`, `isBytes`, `Oop(character:)` and
  `Oop(smallInteger:)`: each case a form answers is a case the primitive
  answers the same, with no allocation, stop or failure; a form reads the
  header from the entry and the body through the state word loaded for
  that read; the way on (the receiver's slot, the caller's resume entry,
  the caller's fp and hdr) is `k_prim`'s "go on" word for word. A form
  takes no token as `k_prim` does: no stop lies between the caller's send
  and the form's answer, as for a compiled leaf's own return. No fault
  found.
- **The class table.** Its writers found again by a grep of the main
  session's own (`registerClass`, `unregisterLastClasses`, `setClassOop`,
  `makeClassHole`, `becomeForward`'s rewrite, the snapshot loader's
  append, `free`): the agent's seven, each before the VM, after it or
  inside `inStop` or `stopWorld`. The table holds oops, which a moved
  body does not change.
- **The added blocks.** Two things suspected and read away:
  `requestNamesAMethod` on a literal reads the entry table only (the
  state word and the header are the entry's two words), so the compile
  thread reads no body that is not pinned; and `publishCompiled` makes
  the republication wait (`nativeRebindWait`) for every member of a
  batch, an added block among them. The model's change read: N added at
  the facts' read, its slot cleared by its death, the rule off finding
  claim 4.
- **Read against the brief's Tests list**, two items are narrower than
  the list and were not said: `classOfReadsTheTableAfterItGrewInAStop`
  grows the table and removes no class; the store table's test
  (`theStoreTableOfTheCompileThreadsShapesNamesEveryStore`) lowers with
  the flags of parts 1b and 2 and none of this part's, and its facts
  hold no primitive method. Also found: the doc comment of
  `NativeSpecialWords` in `Workers/Worker.swift` now sits above
  `NativePart3Words`.
- **Step 1.** The ceilings' arithmetic done again from `price-1.txt` and
  the counts: each as the table has it but the hot pc's, which is 4.6
  percent by the table's own price and not "under 2.7". One price
  repeated (`z3.txt`): `byteAt:` under the hot JIT 452.4 and 453.3
  instructions and 67.4 and 68.2 cycles an iteration over the base, the
  agent's 453.0 and 67.7.
- **Runs of its own** (`w3.sh`, `w3-log.txt`): `just model-check` 98
  tests, rc 0; the new and changed suites in a debug build, 35 tests in 6
  suites (`v7-suites.txt`: `PrimFormsTests`, `ExecFormsTests`,
  `BlocksWithMethodTests`, `DependencyTests`, `SwitchTableTests`,
  `TallyRuleTests`, the layout tests, the store table's test, the part 3
  random suite with 135 to 182 blocks added a configuration);
  `KAJO_PRIM_FORMS_BROKEN=slotat` traps with "KajoVM/ObjectMemory.swift:241:
  Assertion failed" (`v7-broken-slotat.txt`); `scripts/lower-build.sh
  test` 34 of 34; `scripts/check-tier-test.sh` 280 checks, ok.
- **The disassembly diff** by the main session (`z8/out/list.txt`,
  61b21e9 against 6885bbd): 430 functions compared, 429 the same,
  `interpret` among them (1543 lines); the specialized
  `Interpreter.init(image:)` differs (the worker's new last field) and
  three `Array<NativeReqDep>` specializations are the start's only.
- **The rule.** The file's hash is the one noted before the agent
  started. A reader of the main session's own (`rd3.py`, part 2b's
  `rd2b.py` changed for the arms, the rows, each switch's counter and
  the fewest-switches clause) over both blocks (`read-mine-run1.txt`,
  `read-mine-run2.txt`): the agent's ratios to four digits, every clause
  YES for P, PE and PEB in both, no clause near; the first block names
  PEB (PE at 1.0208 of it in K's wall clock, bound 0.0150), the second
  PE (1.0131). The defaults in the code are the second block's, and
  6885bbd changes the default, its test and `jit-default`'s check and
  nothing else.
- **Launches of its own** (`z3.py`, `z3.txt`; the head's release `kajo`
  built by `w3.sh` with its own image, the start's from the agent's
  `rule/S`; K, two launches an arm, rotated): the default with nothing
  set says `jitPrimForms=1 jitExecForms=1 jitBlocks=0` and reads 0.915
  of the twins' wall clock and 0.939 of their CPU (the spelled-out PE
  0.903 and 0.931), 0.930 and 0.949 of the start's; the twins against
  the start 1.016 and 1.010, where the block's eighteen launches read
  1.0055 and 1.0007. Every launch 268 of 268.
- **The tier from its files** (`check/`): `failed=1` on 2022328, the one
  failure `matrix-iphone` at its build (CoreSimulator out of date, the
  CoreDevice plug-in not loading); every gate `leftover=0`; `margins.md`
  with no THIN and no PAST row; against part 2b's tier `arc-check` and
  `seeded` much shorter (warm builds: `Build complete` in 0.57 s where
  part 2b's read 152 s) and `tsan-load` 3564 s against 4094; the A/B's
  1-worker rows 0.991 to 1.008 at equal instructions with the loop at 0
  and 32 mod 64; the Mac matrix 159 rows, 12 frames missed in 3 ring
  rows under the oracle, no fallback; Xcode 27.3/27C47 on the run's
  first line and each Xcode gate's.
- **The doc and the tree.** The agent's hunks are one, at the file's
  end; the brief above them is unchanged; no process and no container
  of the agent's alive; the tree clean; no token and no environment dump
  in a kept file (the launcher hands its own environment to its
  children and writes none of it).

Not verified: the agent's sanitizer, release, Linux and seeded runs by
hand (read, not repeated); the development tests by launches of the
main session's own; the tallies' readings; why the two blocks differ on
the blocks' gain.

## Part 4: allocation in compiled code

Briefed 2026-12-15 by the main session while the owner was away, from a
reader's facts (`~/kajo-scratch/inlining/v4/facts.md`, read at c2d79ed;
a fact is checked in the code before it is leaned on) and part 3's
tallies (`~/kajo-scratch/inlining/v3/step3/`). The defaults are decided
by a rule written before the agent started
(`~/kajo-scratch/inlining/v4/rule.txt`, with its time and hash).

### Where compiled code still calls the VM

With part 3's defaults a run of the kernel's 268 tests makes 16.4 million
calls from compiled code into the VM (23.3 million on the development
tests), and two thirds of them allocate:

| way in | kernel's tests | development tests |
|---|---:|---:|
| `push_closure` (VT_EXEC) | 6.97 million | 9.83 million |
| `push_new_array` (VT_EXEC) | 1.20 million | 1.68 million |
| `basicNew:` (primitive 3) | 1.13 million | 1.70 million |
| `basicNew` (primitive 4) | 0.88 million | 1.43 million |
| `copyFrom:to:` (primitive 127) | 0.31 million | 0.45 million |

By part 3's prices (a closure made 57.6 cycles under the hot JIT,
`basicNew` 62.5) that is at most about 5 to 6 percent of the kernel's
tests. No counter says how many closures need a home or copy values, how
large the Arrays are, or which classes `basicNew` is sent to (the
facts' H8).

What the reader found (the facts' letters):

- The VM's own fast path is three tests on words of the worker's
  `NurseryAlloc` (`bytes > fastLimit`, `top + bytes > end`, `next ==
  stash.count`), two plain stores (`top`, `stash.next`), then the body
  (the back reference, the fill), the entry's header word and last the
  entry's state word, all plain stores (B4 to B6). It counts nothing:
  the counts come from `stash.next` and `top` (B20).
- Every stress flag that acts at an allocation acts through one of those
  three words (`fastLimit` 0, a small `end`, a small `stash.count`), and
  a VM with no nursery has a nil `young` pointer (E1 to E9).
- No thread but the owner touches the stash or the limits of a running
  owner's nursery outside a stop; another thread reads an owner's `top`
  only at the owner's own poll, by proxy while the owner is outside the
  VM or blocking, or in a stop (C6, C21). The walks of fresh eden stop
  at a recorded top (C7, C12).
- The entry sweeps take a handed-out entry whose header is not young for
  a promoted one (C4): "bump `next`, then write the header" is safe only
  because nothing can stop between the two (S5).
- A store into a brand-new young object does nothing but the store when
  the value is an immediate, old, or young in the holder's own nursery;
  a value young in another nursery is remembered (D6 to D8, S2). A fresh
  object is never RELOCATING (D12). The VM's `pushClosure` nevertheless
  makes every fill a barrier store (S1).
- A closure whose block needs its home takes the home from the
  enclosing closure (a block frame) or materializes a Context (a method
  frame, unless the frame already has one) (A4, A5). The facts' text
  does not carry a block literal's `needsHome` (G6).
- Primitives 3 and 4 read the class's format word, a second array
  beside the class table with writers of its own; the reshape's writer
  was not traced to a stop (A22).
- The model's allocation is one atomic step; no model and no test has
  an entry taken and a body not yet filled (S7, I9). The store table has
  no purpose for a store into the nursery's state, an entry or a fresh
  body (S10).

### What is built

Compile thread only: every new shape is under a flag `kajo aot` never
sets. A form takes the cases in which the VM's own path does the bump
and nothing else, in the VM's order of stores, with no call and no poll
between its first store and its last; every other case is the call it is
today.

**Step 0: leftovers of part 3, each its own commit.**

1. The store table is made with every flag the compile thread sets and
   facts that hold a primitive method with a form; every store has its
   row. The table gets purposes for this part's stores (the nursery's
   state, a fresh body, a fresh entry's header, a fresh entry's state
   word) and `scripts/store-check.awk` reads them: a fresh object's
   stores are plain, and in an allocation the state word's store is the
   last. Its broken variant: the state word stored first.
2. `class_of` across a class removed and its index taken again (the
   brief of part 3 asked for it).
3. A byte object held RELOCATING under a primitive form, as the
   relocation tests hold an Array.
4. The forms at an inlined site, priced only: what a `byteAt:` costs
   with the form at the site against the form in the activation, by a
   scratch lowering (never committed), and the ceiling on the kernel's
   tests. Built only if the owner says so after the number.
5. The doc comment of `NativeSpecialWords` in `Workers/Worker.swift`
   back above its struct, the file's line count kept.
6. `just ios-check` and `just apps` run before any block of the rule
   (part 3's rule ran twice for want of it); said in the hand-back with
   their times.

**Step 1: counts and prices, before any allocation code.** The tally
(`KAJO_JIT_TALLY=1`, by hand) splits, on both test rows: `push_closure`
by home (none; the enclosing closure's; a Context the frame already has;
a Context to make) and by copied count; `push_new_array` by size;
primitives 3 and 4 by the class's kind (fixed, variable, bytes, words),
by size bucket and by the ten classes sent most; and how many values
stored into a fresh closure are young in another nursery. Prices for
the two kernels part 3 lacks (`push_new_array`, `basicNew:` of an Array
and of a String). The table says what each step below can buy at most;
it is written into the doc and committed before step 2's code. A step
or a case whose ceiling is under half a percent of the kernel's tests
is not built, and said.

**Step 2: the allocation's words, and `push_new_array`**
(`LOWER_ALLOC_FORMS`). Before the code, a table in the doc of every
reader and writer of the words the form touches (`top`, `end`,
`fastLimit`, `youngMark`, the stash's `base`, `next` and `count`, a
handed-out entry's two words, the body), each with its thread and the
protocol that keeps it apart from a worker between two polls, found by
the agent's own grep and read (the facts' section C is the start, not
the answer). If any reader can meet a worker between its bump and its
last store, the form is not built and the finding is the hand-back's
first line.

Then the constants (the worker's `young` pointer, `NurseryAlloc`'s and
the stash's fields, the back reference's shape; the layout hash and the
versions move) and one function of the lowering that is the VM's
`placeYoungIfRoom`, `placeYoung` and `initializeObject`, test for test
and store for store: a nil `young` pointer or any of the three tests
failing is the VM's call as today; the nursery's words are loaded at
every allocation and never kept across a call. `push_new_array` is its
first user (an Array of n nils, no fill but the allocation's). A
counter a form in the worker's last field.

**Step 3: `push_closure`.** The facts' text gains what a block literal
needs (its `needsHome`; the version moves). A closure is made in
compiled code when its home needs no allocation (the block needs none;
or, if step 1's count says they matter, the enclosing closure's home or
a Context the frame already has) and every value that goes into it (the
receiver, the home, the copied values) is an immediate, old, or young
in this worker's nursery, tested before the bump; then the body is
written with the values in place of the fill. Any other case is
VT_EXEC. Before the code, the table of step 2's kind for the fills:
each store of `pushClosure`, what `storeWithBarrier` does for a fresh
holder by the value's kind, with file and line; the form may skip only
what that table shows to be nothing.

**Step 4: primitives 4 and 3** (`LOWER_ALLOC_PRIMS`), in the primitive
method's activation as part 3's forms are. Before the code, the class
formats' writers listed as the class table's were, the reshape's among
them; a writer that runs beside workers ends the step. The checks are
`primBasicNew`'s in its order; the cases are a fixed pointer class, and
by step 1's count a variable pointer class and a bytes class, each
within the fast limit; the word kinds, sealed classes, large objects and
every failure are `k_prim`.

**Blocks with their method** (part 3's switch, built and off) are an
arm of this part's rule again: closures made in compiled code are what
they were to be read beside.

**The defaults.** Each step's switch is off until the rule names it.

### Tests

- The allocation function against the VM's: for sizes from 0 slots to
  the fast limit and one past it, an eden with room for exactly one
  more, a stash with one entry left and none, `fastLimit` 0, no
  nursery: the form's answer and every word it leaves (`top`,
  `stash.next`, the body, the header, the state word) equal to what the
  VM's path leaves for the same request; the VM called for exactly the
  cases the three tests refuse.
- Each form's answers equal to the interpreter's on its own table of
  cases (a closure with 0 to 4 copied values, each kind of home; Arrays
  of 0, 1, 255; each class kind and the refusals of `primBasicNew`),
  its counter, and the VM called for the cases it leaves.
- A value young in another nursery stored into a fresh closure: the
  state held with two workers, the form leaves for the VM and the
  holder is remembered; the broken variant (the test left out) loses
  the object or fails the young verifier, said which.
- The heap, nursery and young verifiers after a program that allocates
  through every form, in a build and at a level where they run
  (`verify=all`, `verifies` above 0), under `young=offload` and
  `young=stw`.
- Broken variants, each failing a named check: no `stash.next` bump, no
  back reference, the `end` test left out, the `fastLimit` test left out
  (under `collectAtEveryAllocation`), the young mark left out, the state
  word stored first (the store table's order).
- The random programs under the hot JIT with this part's switches on,
  tallies of their own, in every configuration part 3's suite runs and
  those that act at an allocation (`tinyNurseries`, `tinyEntryChunks`,
  `scavengeEveryAllocation`, `offloadCollection`,
  `backgroundCollection`, `exhaustedReserveOffload`); the forms'
  counters above 0 where the configuration lets the fast path run and 0
  under `collectEveryAllocation`, each asserted.
- The kernel's tests and the development tests under the hot JIT with
  the switches on and the verifiers at `all`, once each, by hand, the
  line quoted.
- An older module refused at the bind.

### The bar

- `interpret` and every checked function of the hot path the same, or
  each difference named with its reason; new words of the worker are in
  its last field.
- `kajo aot`'s objects the start's byte for byte in the three
  configurations once the versions and the new constants are put back
  (a scratch build, as part 3's); `scripts/native-sends.txt` and
  `native-cc`'s ceiling unmoved.
- The young-collection model: no protocol changes, so no step is added;
  the doc says which of the model's assumptions the form leans on (the
  allocation is one step of the owner between two polls) and where the
  code keeps it.
- No provisioning rule worse: on both test rows the scavenges, the
  stalls and the fallbacks of the candidates beside the twins', said.
- The A/B beside its control, interpreted and under `--jit hot`, the
  loop's place printed on both sides.
- The rule's reading, and the defaults in the code what it names, with
  the tests that read a default and `jit-default`'s check changed in
  the same commit.
- The core tier on the final code commit. `matrix-iphone` fails at its
  build until the owner installs Xcode 27.3's device components; a tier
  whose one failure is that is said so and not run again.

### Questions, each built as recommended (the owner may reverse)

1. A closure's fills are plain stores after a test of each value, not
   the VM's barrier store each. Recommended: yes; the barrier does
   nothing for those values, and the table of step 3 is what shows it.
2. Primitives 3 and 4 in this part. Recommended: yes, if step 1's
   ceiling passes half a percent.
3. Blocks compiled with their method decided again by this part's rule.
   Recommended: yes.
4. The foreign-function interface follows this part, whatever it
   leaves. Recommended: yes; the owner's order was the JIT, then the
   FFI.

## Part 4 as built

### What is not met, said first

- **The tier ran four times.** The first (8780f9f) found a fault of this
  part's in `native-jit` and was stopped; the second was killed by the
  end of the agent's session; the third read `failed=1` on `new-check`,
  a warning in this part's by-hand tally that only Xcode's optimizing
  build of the frameworks gives; the fourth, on 9b52647, `failed=0` in
  11 290 s. Below, "The tier, four runs".
- **The first closure form ran a freed block method** under `--jit all`:
  it folded the block literal into the code and the method hash covers no
  block literal. Every test and the rule's first block had passed over it
  (the tests and the rule's rows never recompile a method into a reused
  entry while its old code is bound). Fixed in 99306a3 (the literal read
  at every closure, `needsHome` tested at run time) with a test that fails
  on the old form.
- **The rule ran twice and the default changed from ANB to AN.** The first
  block (ea52a3f) named ANB; the code then changed, and the second block
  (99306a3) put AN within 0.005 of ANB's bound, so change 3's second block
  was run and the pooled comparison named AN. The reader's verdict line
  in `read2-pooled.txt` still says ANB (it joins the pooled comparison to
  a single block's clause); the clause was read by hand from its numbers
  and the reader not changed.
- **Not built, by the brief's clauses on step 1's ceilings:** `push_new_array`
  (0.37 and 0.48 percent), `basicNew:` of byte objects, closures that need
  a home context. Step 0 item 4 (the forms at an inlined site) was priced
  by arithmetic, not by a build (a ceiling of 1.6 percent of K), and not
  built.
- **Step 0 items 2 and 3** (`class_of` across a reused index, the forms on
  a relocating byte object) pass on the starting commit too and have no
  broken variant: they hold what was argued, they show no fault.
- **Narrower than the brief's list:** the `collectAtEveryAllocation` case
  sets `fastLimit` to 0 through a test seam (that configuration refuses
  the JIT's ask seam); the random suite asserts closures made in compiled
  code and nothing for `basicNew`; `primBasicNew`'s refusals are in the
  step 4 table and the form's tests, not in a test of their own; steps 2
  to 4 are one code commit (b2ed9de), not three.
- **`kajo test` prints no stalls, fallbacks or young collections**, so the
  rule's collectors clause was read from the pauses, scavenges, full
  collections and `collections` it prints and from the C rows.
- **`basicNew` on a String** reads 1.06 to 1.07 with the primitives on
  (the activation's frame and the checks before the bump; `basicNew` on a
  fixed class 0.66).
- **Rows past the A/B control by the letter** on bccf07e: interpreted
  `alloc` 0.966, `arith` and `st-closures` 1.008 at 1 worker; under the
  JIT `ivars` 1.025 (instructions 1.009, not read) and `storeheavy` 1.017.
  The tier's own A/B on 9b52647 reads instructions 1.000 to 1.001 on every
  row.
- **Xcode 27.3's device components were installed at 17:12** inside the
  first run's `tsan-load`; runs 3 and 4 ran every Xcode gate after it and
  `matrix-iphone` builds and passes again.


Built 2026-12-15 by part 4's build agent, from 45d468b. The prompt is
`~/kajo-scratch/inlining/v4/prompt.md`; every raw file named below is under
`~/kajo-scratch/inlining/v4/`. Toolchain: swift.org 6.4.2 first on PATH.

### Step 0

1. **The store table's purposes for an allocation** (c64387a). The lowering
   has four more purposes, `STORE_NURSERY` (4: the nursery's `top` and the
   stash's `next`), `STORE_FRESH_BODY` (5), `STORE_FRESH_HEADER` (6) and
   `STORE_FRESH_STATE` (7), and `scripts/store-check.awk` reads them: an
   allocation's stores are plain (no `stlr`), and in a function a state
   word's store closes the allocation whose stores came before it (a 7 with
   none open, a 5 or 6 after a 7 before the next 4, or stores left open at
   the function's end each fail with a line; the summary line ends `alloc=
   state= order=`). `theStoreCheckReadsAnAllocationsOrder` runs the check on
   a fixture written in the test: the VM's order passes, and the state word
   first, a body store after the state word, an allocation left open and a
   `stlr` among them each fail (`step0/item1-store-table.txt`). The JIT's
   store table (`theStoreTableOfTheCompileThreadsShapesNamesEveryStore`) now
   lowers with every flag the compile thread sets (the primitive and the
   exec forms too) and facts that hold a primitive method with a form and a
   method with `class_of` and `push_new_array`: 877 stores, every one with
   its row, 12 heap stores, each a `stlr`. The broken variant the brief
   names (the state word stored first) needs the allocation's code: it is
   step 3's (below).
2. **`class_of` across a class index taken again** (da7cc60):
   `Part4LeftoverTests.classOfFollowsAnIndexTakenAgainByAnotherClass`. In a
   stop the probe class's index is made a hole and given another class's
   object and format, as `removeClass` and the define primitive do; compiled
   `class_of` and interpreted `class_of` both answer the new class, and the
   old one after the index is put back (`formClassOf=3`). It tests part 3's
   code: it passes on the starting commit and has no broken variant.
3. **A byte object held RELOCATING under the primitive forms** (dfec461):
   `byteAtAndByteSizeThroughTheFormsOnARelocatingByteArray`. A ByteArray
   promoted by the sparse cycle's scavenge, begun and copied by the
   relocation steps and not switched (`relocating=true`): `byteAt:` 1 to 8
   and `byteSize` through their forms answer its bytes and 8
   (`formByteAt=8 formByteSize=1 helper132=0 helper133=0`,
   `step0/items2-3.txt`). Part 3's code; passes on the start, no broken
   variant.
4. **The forms at an inlined site: priced, not built**
   (`step0/item4-price.txt`). Not by a scratch lowering (a deviation): by
   part 1b's measured saving of a send made inline (about 3.7 ns) times the
   forms' answers in part 3's tally files. On K: 13 976 274 answers, 51.7 ms
   of 3175 ms, 1.6 percent (`byteAt:` alone 0.67 percent); on T 0.76
   percent. Built only if the owner says so.
5. **`NativeSpecialWords`' doc comment** back above its struct (8694d42),
   `Workers/Worker.swift` still 282 lines.
6. **`just ios-check` and `just apps`** before the rule's block: see "The
   default: the rule".

### Step 1: the allocations' counts and prices

The tally (`KAJO_JIT_TALLY=1`) has a split of the allocations
(`NativeSlowTally.alloc`, the run line's `jitSlowAlloc`), counted in the
counted wrappers before the VM runs the instruction or the primitive:
`push_closure` by home and by copied count, closures with a value young in
another nursery, closures with no home and every value an immediate, old
or young in the worker's nursery; `push_new_array` by size; primitives 3
and 4 by the class's kind, primitive 3's body bytes and the class
(06f625b; `AllocSplitTests` checks the split on a
loop of known allocations). One launch of each row with the start's code
and this split (`step1/bin`, `step1/tally-K.err`, `tally-T.err`):

| | K | T |
|---|---:|---:|
| `push_closure` | 6 446 767 | 9 841 763 |
| of which no home | 3 549 264 | 5 357 910 |
| a Context the frame has | 28 613 | 38 543 |
| the enclosing closure's home | 0 | 299 |
| a Context to make | 2 868 890 | 4 445 011 |
| copied 0 / 1 / 2 / 3 or more | 290 987 / 5 722 040 / 432 030 / 1 710 | 486 594 / 8 790 836 / 543 752 / 20 581 |
| a value young in another nursery | 0 | 0 |
| no home, every value allowed | 3 549 264 | 5 357 910 |
| `push_new_array` (all of size 1 to 8) | 1 173 854 | 1 703 076 |
| primitive 4: fixed classes (all) | 974 521 | 1 426 056 |
| primitive 3: variable (Array 991 990 on K) | 992 019 | 1 504 640 |
| primitive 3: bytes (ByteArray, String) | 141 447 | 195 187 |
| primitive 3: bodies over 8184 bytes | 715 | 1 007 |

Prices (`step1/price.py`, `price-start.txt`, `price-start-read.txt`): micro
kernels of one thing an iteration, ten million iterations, five launches an
arm rotated, the worker's instructions and cycles over the base kernel;
`newArray` (`x := {}`, `push_new_array 0`), `basicNewArray` (`Array
basicNew: 3`) and `basicNewString` (`String basicNew: 8`) are this part's,
`basicNew` and `closure` part 3's again:

| kernel | interpreted instr / cycles | `--jit hot` instr / cycles |
|---|---:|---:|
| newArray | 154.5 / 21.3 | 306.3 / 44.2 |
| basicNew | 343.6 / 46.5 | 445.7 / 62.2 |
| basicNewArray | 368.7 / 52.1 | 463.3 / 63.3 |
| basicNewString | 377.5 / 50.9 | 472.1 / 64.7 |
| closure | 242.3 / 32.2 | 394.5 / 56.5 |

Ceilings (the whole price saved, at 3.1 GHz as part 3 counted, against K's
4.53 s of CPU and 3.49 s of wall clock and T's 6.21 s and 10.5 s from part
3's rule block):

| case | K CPU | K wall | T CPU | T wall | built |
|---|---:|---:|---:|---:|---|
| `push_closure`, no home | 1.43% | 1.85% | 1.57% | 0.93% | yes (step 3) |
| a Context the frame has | 0.01% | 0.01% | 0.01% | 0.01% | no |
| the enclosing closure's home | 0.00% | 0.00% | 0.00% | 0.00% | no |
| a Context to make | 1.15% | 1.50% | 1.30% | 0.77% | no: the brief takes no home that needs an allocation |
| `push_new_array` | 0.37% | 0.48% | 0.39% | 0.23% | **no**: under half a percent on both rows |
| `basicNew`, fixed | 0.43% | 0.56% | 0.46% | 0.27% | yes (step 4) |
| `basicNew:`, variable | 0.45% | 0.58% | 0.49% | 0.29% | yes (step 4) |
| `basicNew:`, bytes | 0.07% | 0.08% | 0.07% | 0.04% | no |

So `push_new_array`, the brief's first user of the allocation function, is
not built (by the brief's clause; a deviation from its step 2's text): the
function's first users are the closure (step 3) and primitives 4 and 3
(step 4), and its tests run through those. Primitives 3 and 4 together are
1.0 percent of K's wall clock (the brief's question 2: built). The fixed and
the variable kind pass half a percent in K's wall clock and not in its CPU;
the wall clock is taken, as the rule's gain clause takes either. No value
young in another nursery reached a closure in either row (one worker); the
form's test of the values stays, for the random programs' eight workers.

### Step 2: the allocation's words, before the code

Who reads and writes each word the form touches, found by a grep of
`Sources/KajoVM` (`NurseryAlloc`, `.alloc(`, `pointee.young`, `.stash`,
`stash2`, `.top`, `fastLimit`, `youngMark`, `BackRef.words(` walkers,
`blockingBegin`, `leaveVM`) and read site by site (a reader agent of this
session read the sites; the rows are its and were checked against the code
at the lines named). Paths are under `Sources/KajoVM/`. O is the owner, the
worker allocating, on its own thread; S the stopper in a stop (every other
worker parked at a poll or inside its own slow path's stop); P a
participant in a scavenge's parallel phase (inside the stop); X a proxy
under the safepoint mutex; C the young collector thread; M the marker
thread; I a host inspection (a stop).

| site | words | thread | what keeps it from O between two polls |
|---|---|---|---|
| `YoungAllocation.swift` 30-47 (`placeYoungIfRoom`, `placeYoung`) | R `top`, `end`, `fastLimit`, `stash.next`, `stash.count`, `stash.base[next]`, `youngMark`; W `top`, `stash.next`, the body, the entry | O | its own |
| `YoungAllocation.swift` 60-175 (`allocateYoungSlow`), `Generations.swift` 321-352 (`refillStash`) | R/W the stash (base, count by append), `top`, `fastLimit`, `end` | O | its own, in its slow path |
| `Barrier.swift` 66, `Mutator.swift` 22, `Finalization.swift` 35, `NativeInterface.swift` (the tally) | R `young` | O | its own |
| `Owner.swift` 20, 76 | W `top` | O | after its own local collection |
| `Collect.swift` 34-83 (`openYoungCollection`) | R `stash.next`, `top`; W `swap(stash, stash2)`, `top`, `end` | O, mutex held | from its own slow path (`collectOwnNursery`); the swap waits for the previous collection's `done[k]` |
| `Collect.swift` 110-112 | R `top` | O | its own nursery |
| `Collect.swift` 210, 765-812 (local collection's sweep) | R/W O's stash | O | a local collection runs on the owner's thread only |
| `Rounds.swift` 106-109 (H1 work) | R `top`, `edenStart` into `newHalfHi`, `newHalfLo` | O at its poll, or X on C | X only while O is outside the VM or in a blocking region (`Rounds.swift` 280-290) |
| `Scavenge.swift` 54-58, 194-197, 752-781, 922-928 | R/W `top`, `stash.next`, the stash | S | world stopped |
| `Scavenge.swift` 644-697 (`sweepNursery`) | R/W the stash, each handed-out entry | P | inside the stop |
| `Collector.swift` 262-265 | W `stash.next`, `stash.count` = 0 | S | world stopped |
| `Verifier.swift` 325-341, `NurseryVerifier.swift` 253-284, `YoungVerifier.swift` 41-44, `Owner.swift` 379 | R the stash, `top`, eden bodies | S | in a stop |
| `RootScans.swift` 94-98 | R `top` into the marker's ranges | S | the initial mark's stop |
| `NurseryHost.swift` 47-50, 98-100 | R `stash.next`, `top` | I | a stop |
| `NurseryState.swift` 459-510, `YoungAllocation.swift` 346, 365 | W every word, `young` | setup and teardown | the VM not running |
| `Collect.swift` 765-781, offloaded | R/W the handed-out entries of `stash2` | C, while O runs | not O's stash: swapped at the flip, under the mutex |
| `Collect.swift` 684-709 (`scanNewHalf`) | R O's current half's bodies below `newHalfHi` | C, while O runs | below a copy of `top` made at O's own poll (or by proxy while O was outside or blocking) |
| `RootScans.swift` 118-148 (`walkYoungRoots`) | R eden bodies below the recorded tops | M or C, while O runs | below a copy of `top` made in the initial mark's stop |

What it shows:

- **No thread but O reads or writes `top`, `end`, `fastLimit`, the stash
  or `young` while O runs between two polls.** Every other access is in a
  stop, by proxy only while O is outside the VM or in a blocking region,
  or before and after the VM runs. `youngMark` is a `let`.
- **The three walks that run beside O read below a copy of `top`** taken
  at O's poll, in a stop, or by proxy while O was outside: never a body
  between the live `top` and such a copy. A form that bumps `top` and
  writes the body, the header and the state word with no poll between the
  first store and the last is never seen half-built by them, for the same
  reason the VM's `placeYoung` is not (the facts' S4).
- **The entry sweeps** read a handed-out entry's header in a stop (S, P)
  or in `stash2` after a flip (C); a flip and a stop both happen at O's
  poll or slow path, so `next` bumped and the header not yet written is
  never seen (the facts' S5).
- **Compiled code never runs "in a blocking region"**: the native
  interface's wrappers call no `blockingBegin`, `leaveVM` or `enterVM`;
  every `blockingBegin` is paired with its `blockingEnd` inside one Swift
  primitive. So between two of its stores native code is inside the VM and
  not blocking, and no proxy acts for it.
- Found and not this part's: `YoungHost.swift` 265 `flipYoung(worker:)`, a
  test seam, has no precondition that the worker has no thread, where
  `collectYoung(worker:)` at 252 has one.

So the form may be built. The model's assumption it leans on: the young
collection model's `alloc` is one atomic step of the owner between two
polls (`models/Sources/YoungCollectionModel/YoungCollection.swift`
553-577); the code keeps it by having no poll, no call and no load that
can fault between the form's first store and its last, as `placeYoung`.

### Step 3: what the VM's store does for a fresh closure, before the code

`pushClosure` (`ObjectModel/Closures.swift` 37-42) fills every slot with
`m.store(c, slot, value, .closureSlot)`, which is `storeWithBarrier`
(`Nursery/Barrier.swift` 17-46). What each of its parts does when the
holder `c` is the closure the same function has just allocated (young in
this worker's nursery, its slot holding the fill, nil), by the value's kind:

| part | file and line | immediate | old object | young, this nursery | young, another nursery |
|---|---|---|---|---|---|
| barrier word not 0: `storeWithBarriers` | `Barrier.swift` 26-28, `Marking/SATB.swift` 16-33 | the parts below | the parts below | the parts below | the parts below |
| SATB record of the old value (marking) | `SATB.swift` 44-55 | the old value is the fill, nil: never pushed (nil is no candidate; and a young holder whose nursery's root scan is done returns at 50) | same | same | same |
| young deletion record of the old value | `Mutator.swift` 14-39 | the old value nil: returns at 15 | same | same | same |
| the post-store check | `ObjectMemory.swift` 239-253 | a fresh entry is never RELOCATING (its state word is its body's offset, and the young collector sets RELOCATING only inside Y's ranges, recorded at the owner's slow path; the facts' D12): succeeds | succeeds | succeeds | succeeds |
| the insertion barrier | `Barrier.swift` 38-44 | nothing (not a reference) | nothing (the value's header not young) | nothing (`(holder ^ value) & youngNurseryMask` is 0) | `rememberSlow` (`Barrier.swift` 65-81): counted, and with young collection beside the workers (`rememberYoungHolders`) the holder's remembered bit set and the holder pushed on this worker's buffer |
| the store itself | `ObjectMemory.swift` 239-253 | a seq_cst store of the slot | same | same | same |

So for an immediate, an old object or a value young in this nursery the VM's
store does nothing but the store (and counts SATB slow calls while the
barrier word is set); for a value young in another nursery it remembers the
closure. The form stores the slots plainly with the body and leaves for
VT_EXEC (the whole instruction, as today) when any value is young in
another nursery, tested before the bump with the insertion barrier's own
test against the nursery's young mark. The plain store is the allocation's
own initialising store (amendment 13, `initializeObject`'s relaxed
stores), which the young-collection model's `alloc` makes; the VM's
seq_cst store of a fresh slot buys no ordering a reader can use, since no
thread can reach the closure before its oop is published (the step 2
table). The values: the block method is a literal of a verified method,
old and pinned for good (`materialize` stores it raw for that reason,
`Frames.swift` 100); the home is nil (the form takes only blocks with no
`needsHome`, which the facts' new `bhome` line names); the receiver and the
copied values are tested.

The facts gain, for each method, a `bhome` line: the literal indexes of the
block methods its `push_closure`s make whose flags have `needsHome` (read
from the heap by `liveNativeMethodInfo` from the verifier's literal kinds,
and by `nativeHomeLiterals` for `kajo aot`). The facts' version is 7.

### Step 4: the class formats' writers and `primBasicNew`'s checks, before the code

The class format words are `CollectorState.classFormats`, a `RawArray`
beside the class table, appended and popped with it. Its writers (grep of
`classFormats` and `setClassFormat` over `Sources/KajoVM`):

| writer | file and line | when |
|---|---|---|
| `registerClass` (append), `unregisterLastClasses` (pop), `makeClassHole` | `ObjectMemory/Roots.swift` 57, 67, 94 | the image loader (before the VM), the define primitive's and `freeObsoleteClasses`' stops (`ObjectModel/LiveClasses.swift` 50, 69, `inStop` 95-98) |
| `setClassFormat` from the loader | `Loader/Image.swift` 80-81, 273-274, 312, 716 | before the VM runs |
| `setClassFormat` from the define primitive | `ObjectModel/LiveClasses.swift` 284, 296 | in its stop (`inStop`, 50) |
| `setClassFormat` with the sealed bit (`removeClass`) | `ObjectModel/LiveClasses.swift` 779 | in its stop (62) |
| `commitReshape`'s named-slot count | `ObjectMemory/Reshape.swift` 142 | the redefine primitive's stop (`LiveClasses.swift` 56, 626-642) and `reshape` ("World stopped", Reshape.swift 40) |
| the snapshot loader's append | `ObjectMemory/Snapshot.swift` 294 | before the VM runs |

No writer runs beside running workers. The storage's address and the
class count are loaded from the collector's state at every use (the class
table's way of part 3's `class_of`), never kept.

`primBasicNew` (`Interpreter/Primitives.swift` 108-137), its checks in
order, and what the form makes of each:

| check | the VM | the form |
|---|---|---|
| the receiver a behavior | `isBehavior`: an object whose class's format has the behaviors bit | the receiver not an immediate, its class index's format word has the bit |
| the size a SmallInteger (3) | `size.isSmallInteger` | bit 0 |
| the class index slot a SmallInteger above 0 and below the class count | 110-111 | the same, the count read at this use |
| not SmallInteger's, SmallFloat's or Character's | 113 | three compares |
| not sealed | `isSealed` | the format's sealed bit |
| the class table's entry is the receiver | `classOop(ci) == cls` | the entry read at this use |
| the size not negative | 117 | the same |
| fixed: size 0, `named` slots | 119-121 | the same (4 always size 0) |
| variable: named + n up to `maxLargeCount`, large past a block | 122-127 | n at most a block's slots before the add, then named + n at most `Header.maxSlots`; past it `k_prim` (the VM's large path) |
| bytes and words | 128-136 | `k_prim` (step 1: under half a percent) |
| the allocation | `m.allocate`, the fill nil | `alloc_young` with nil in every slot; any of its tests failing is `k_prim` |

A failure of any check is `k_prim`, which runs the VM's primitive and its
checks again: the form decides nothing the VM would answer otherwise.

### Steps 2 to 4: the code (b2ed9de)

One commit holds the allocation function and both of its users (a
deviation: the brief has a commit a step; the two switches are measured
apart below, each by its own before and after). Compile thread only:
`kajo aot` sets neither flag.

- **The allocation function** (`F::alloc_young`, `lower/src/lib.rs`): the
  VM's `placeYoungIfRoom`, `placeYoung` and `initializeObject` restated.
  The worker's `young` pointer is loaded (nil: the VM's call); the three
  tests in the VM's order on words loaded at this allocation (`bytes >
  fastLimit`, `top + bytes > end`, `next == stash.count`); the entry index
  from `stash.base[next]`; then every load done (the heap's and the
  table's bases, the young mark) and the stores in the VM's order: `top`,
  the stash's `next`, the back reference (`index | words << 32`), the
  slots (the values, or a loop of the fill), the header with the young
  mark, the state word last. No call, poll or load lies between the first
  store and the last. Each store carries its purpose for the store table
  (4 to 7), and `store-check.awk` finds them plain and in order in the
  object the compile thread's flags make (`theStoreTableOfTheCompileThreadsShapesNamesEveryStore`:
  36 allocation stores and 6 state words, `order=0`; with
  `LOWER_BROKEN_ALLOC_STATE_FIRST` `order=12` and "FAIL state word stored
  with no allocation open").
- **The constants** (`NativeLayout.constants`, every offset from the
  declarations): `W_YOUNG`, `NA_TOP`, `NA_END`, `NA_FASTLIMIT`,
  `NA_YOUNGMARK`, `NA_STASH_BASE`, `NA_STASH_NEXT`, `NA_STASH_COUNT`
  (`MemoryLayout<NurseryAlloc>` and `<EntryStash>`; no field of
  `NurseryAlloc` moved), `BACKREF_WORDS_SHIFT` (`BackRef.wordsShift`, new,
  32), `HDR_MAX_SLOTS`, `CLOSURE_HOME`, `GC_CLASS_FORMATS`, `GC_CLASS_COUNT`
  (`RawArray.countOffset`, new), `CLASS_INDEX_SLOT`, `FMT_NAMED_MASK`,
  `FMT_KIND_SHIFT`, `FMT_SEALED_BIT`, `FMT_BEHAVIORS_BIT`, and the worker's
  `W_NALLOC_CLOSURE`, `W_NALLOC_BASICNEW`, `W_NALLOC_BASICNEWN`
  (`Worker.part4`, `NativePart4Words`, the worker's last field). The
  interface's version is 9 and the facts' 7.
- **Step 3, `push_closure`** (`LOWER_ALLOC_FORMS`, `F::form_closure`;
  `NativeJitConfig.allocForms`, `KAJO_JIT_ALLOC_FORMS`): a plain
  `push_closure` whose block literal the facts' `bhome` line does not name.
  The receiver and the copied values are tested before the bump with the
  insertion barrier's own test against the nursery's young mark (an
  immediate, an old object or one young in this nursery goes on); the
  closure's slots are the block method (a constant), the receiver, nil and
  the copied values. The oop goes into the operand's variable in place of
  the copied values and reaches the frame by the flush every later VM call
  makes; nothing between the last store and that flush can stop the
  worker, since a stop is reached only at a poll or a VM call, each of
  which flushes first. Any other case, and any test that fails, is
  VT_EXEC with the whole instruction, as today.
- **Step 4, primitives 4 and 3** (`LOWER_ALLOC_PRIMS`, `F::alloc_prim`;
  `allocPrims`, `KAJO_JIT_ALLOC_PRIMS`): in the primitive method's
  activation, the step 4 table's checks, then `alloc_young` with nil in
  every slot, the answer in the receiver's slot and the caller's resume
  point, as part 3's forms answer; a fixed class (both) and a variable
  class within a block (3); every other case `k_prim`.
- **`push_new_array`: not built** (step 1's ceiling, 0.37 and 0.48
  percent of K).
- **The counters**: `jitAllocClosures`, `jitAllocBasicNew`,
  `jitAllocBasicNewSize` on the run line and the native event, and the
  switches as `jitAllocForms`, `jitAllocPrims`.

The tests (`Tests/KajoVMTests/Native/AllocFormsTests.swift`), each line of
the brief's Tests list:

- *The allocation function against the VM's*
  (`AllocFormsTests.theFormLeavesTheWordsTheVMsPathLeaves`): `basicNew:` of
  Array for 0, 1, 2, 3, 255 and 1023 slots (the default fast limit is 8192
  bytes: 1023 slots and the back reference) through the form and through
  the VM's primitive (`vNew:`, never compiled), each from the words before
  it: both leave the stash's next entry as the oop, `top` and `next`
  moved by the object, the old top as the state word, the header with the
  young mark, the back reference and nil in every slot (`mismatches=0`,
  the form 6 times, the helper none); 1024 slots go to the helper and come
  back old. `theFormGoesToTheVMForExactlyTheCasesTheTestsRefuse`: a fresh
  VM's empty stash (the VM, which refills), room for exactly one more (the
  form), one word short (the VM), one entry left (the form), `fastLimit` 0
  (the VM), no nursery (the VM): each answer right. Narrower than the
  brief's line: the edges are held by setting the worker's words from the
  test (`VM.setYoungAllocForTest`), not by filling eden and the stash, and
  a stash with no entry left is a fresh VM's.
- *Each form's answers on its table*
  (`AllocClosureTests.eachClosureAnswersAsTheInterpreterAndTheHomeLeaves`):
  closures with 0 to 4 copied values (a cell young in this nursery among
  them), the receiver as a value, and a block with a home (a non-local
  return): the answers the interpreter's, 6 made by the form, the one with
  a home by VT_EXEC. Primitives 3 and 4: `AllocSplitTests` and the two
  tests above (Arrays of 0, 1, 255, a fixed class); not built as its own
  table: the refusals of `primBasicNew` one by one (a byte class, a sealed
  class, a negative size) are reached only through the random programs and
  K and T (not met).
- *A value young in another nursery*
  (`aValueYoungInAnotherNurseryLeavesForTheVMWhichRemembersTheClosure` and
  its broken variant
  `withoutTheValuesTestTheClosureIsNotRememberedAndTheYoungVerifierReports`):
  a cell made on worker 2, copied into a closure made by compiled code on
  worker 1 under `young=offload`; the form leaves (`form=0 vtExec=1`) and
  the VM remembers the closure (`remembered=true`); with
  `LOWER_BROKEN_ALLOC_NO_VALUE_TEST` the form makes it (`form=1`), nothing
  remembers it, and after the cell's other holder is let go a collection of
  nursery 2 frees it under the closure: the young verifier reports
  "reachable entry 771 is free" (`failures=2`).
- *Broken variants*: no `next` bump (`allocMismatches`: "next 1 not 2"), no
  back reference ("back reference 0"), the young mark left out ("header 7
  not 110000000000007"), the `end` test left out (the form allocates past
  an `end` one word short: `past=true`), the `fastLimit` test left out (the
  form allocates with `fastLimit` 0: `form=3` where the sound form reads 0;
  narrower: `fastLimit` set to 0 on the worker, the word the stress flag
  acts through, because a runtime made with `collectAtEveryAllocation`
  refused the test's requests for compiling, not looked into), the state
  word first (the store table's order, above), the values' test left out
  (above). Each fails the check named; the first three are this part's
  own checks of the words the VM leaves, not the heap verifier.
- *An older module refused*: `AllocVersionTests.aModuleOfInterfaceVersion8IsRefused`
  ("interface version 8, this VM's is 9"), and
  `theLayoutHashCoversTheAllocationsWords` (each new constant moves the
  hash).
- The lowering's unit test `the_allocation_forms_lower` (a closure of a
  block with no home makes more code under the flag, one the `bhome` line
  names the same code as without; the primitives lower; the flags' values
  the VM's): `lower-test` 35 of 35.

### Measured and checked before the rule

- **The random programs** (`randomProgramsAgreeWithTheirModelUnderTheHotJitPart4`,
  aa39a7d; `runs/random-part4-1.txt`, `random-part4-offload.txt`): the hot
  JIT with parts 2 and 3's defaults and this part's two switches, in 14
  configurations (part 3's eight and `tinyNurseries`, `tinyEntryChunks`,
  `scavengeEveryAllocation`, `offloadCollection`, `backgroundCollection`,
  `exhaustedReserveOffload`), ten seeds each, tallies of their own (rows in
  the tally rule). Every answer the model's; the closures made by the form
  126 to 168 a configuration, 0 under `collectEveryAllocation` and
  `scavengeEveryAllocation` (asserted); `basicNew:` through the form 0 to
  1422 (the programs send `basicNew:` only; printed, not asserted). The
  first run's `offloadCollection` waited out its 120 s in the hot suites'
  warm run: that run never drove the main worker's turns, which the
  configuration's main tasks need (no hot suite had run the configuration
  before); the warm run now drives them as the checked run does, and the
  configuration passes (a test-only change).
- **The new suites under ThreadSanitizer beside twelve busy loops**
  (`gates/tsan-new.txt`, on b2ed9de's code with ea52a3f's tests): 23 tests
  in 7 suites passed in 341 s, no report, 12 of 12 loops alive; no margin
  past 0.3 of its bound.
- **The verifiers** (`step4/verify-*.err`, b2ed9de's release `kajo`, both
  switches on, `--verify-level all`): K 268 of 268 passed, `verify=all
  verifies=2144`; T 367 of 367, `verify=all verifies=2261`; K beside four
  workers under `--young stw` (`verifies=2363`) and `--young offload`
  (`verifies=2143`), every test passed. The forms made 3.7 to 3.8 million
  closures and 1.95 million `basicNew` objects a run of K there.
- **`kajo aot`'s objects** (`runs/aot/aot-cmp.txt`): the start's and the
  head's objects of the start's kernel image differ in 3.7, 12.7 and 12.2
  million bytes in the three configurations (the method hashes cover the
  interface version); a scratch build of the head with the interface
  version 8 and without this part's constants (`runs/aot/hprime.diff`, the
  lowering reading them as 0 when absent; never committed) makes each
  configuration's object equal to the start's byte for byte (0 bytes
  differ).
- **`just ios-check` and `just apps`** on ea52a3f, before the rule's block
  (`gates/ios-check.txt`, 14:25; `gates/apps.txt`, 14:28): 0 warnings and
  rc 0; the macOS and iOS shells 0 errors and 0 warnings, `compiler ios:
  KajoAOT=0 KajoAppJit=0 lowering=0`. The first `ios-check` on 1f0aa2c
  asked for two `unsafe` markers PATH's toolchain had not asked for, and
  found one it did not want (ea52a3f): the lesson of part 3, kept this
  time before the rule.
- **The new shapes' disassembly** (`disasm/shapes/`, by hand with
  `KAJO_ALLOC_DISASM`): a closure's form in its hot function is straight
  code with no frame (the values' tests, the three allocation tests, the
  stores in order, the counter); `basicNew:`'s activation now saves two
  callee-saved registers (`stp x19, x20`) on entry where the start's was
  one tail call of `k_prim`, so every call of a primitive 3 method pays a
  frame, the form's way or not.

### The default: the rule

`rule/` holds the launcher (`run.py`, part 3's copied and changed for the
arms, the rows and the keys: the collectors' summary line read too), the
reader (`read.py`, part 3's copied and changed for the candidates, the
counters, change 3 and the collectors), `images.sh`, their hashes and time
(`launcher-reader-time.txt`, 14:37, before the first launch), the binaries'
hashes, the tries (`ref.txt`), the block (`run1.txt`, 14:39 to 15:10) and its
reading (`read.txt`). The rule's hash at the run is the one in
`rule-hash.txt` (b3241d31...). H is a plain release `kajo` of ea52a3f, the
last code commit before the defaults' commit, with its lowering; S the same
of 45d468b (`S-tree`). `just ios-check` and `just apps` passed on ea52a3f
before the first launch (above). The arms as the rule names them: A is
`push_closure` alone (`push_new_array` was not built, step 1), AN and ANB;
no arm dropped. Every row's launches were tried once before the block
(`ref.txt`: every row ran; C1x, C2x and C3x take 3.1, 4.5 and 7.1 s, so no
factor was changed; the micro rows take 0.09 to 0.34 s and are reported).
Nothing of Kajo ran beside the block.

| row | q | bound | A/T | AN/T | ANB/T | A/start | AN/start | ANB/start | T/start |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| K | wall | 0.0180 | 0.9803 | 0.9806 | 0.9556 | 0.9829 | 0.9832 | 0.9582 | 1.0027 |
| K | CPU | 0.0154 | 0.9949 | 0.9945 | 0.9767 | 0.9999 | 0.9994 | 0.9815 | 1.0050 |
| T | wall | 0.0150 | 0.9915 | 0.9887 | 0.9886 | 0.9887 | 0.9859 | 0.9858 | 0.9971 |
| T | CPU | 0.0150 | 0.9906 | 0.9831 | 0.9876 | 0.9841 | 0.9767 | 0.9812 | 0.9935 |
| C1x st-sends | wall | 0.0150 | 0.9972 | 1.0004 | 0.9997 | 0.9965 | 0.9998 | 0.9991 | 0.9994 |
| C2x st-ivars | wall | 0.0150 | 0.9999 | 0.9982 | 1.0004 | 1.0002 | 0.9984 | 1.0007 | 1.0002 |
| C3x st-closures | wall | 0.0150 | 0.9964 | 0.9995 | 0.9976 | 0.9948 | 0.9979 | 0.9960 | 0.9984 |
| M:closure (reported) | wall | 0.0284 | 0.4862 | 0.4820 | 0.4866 | | | | |
| M:basicNew (reported) | wall | 0.0216 | 0.9925 | 0.6590 | 0.6505 | | | | |
| M:basicNewArray (reported) | wall | 0.0280 | 0.9842 | 0.6725 | 0.6678 | | | | |
| M:basicNewString (reported) | wall | 0.0245 | 0.9970 | 1.0683 | 1.0684 | | | | |

The C rows' CPU reads as their wall clock to the third digit (`read.txt`).

- A: P1 YES (K wall 0.9803 under 0.9820; near: by 0.0017, less than K
  wall's twin 0.0092); P2 YES (C1x and C2x controls: no closure made
  there); P3 YES; P4 YES (3.78 and 5.39 million closures); P5 YES (1.007,
  1.000); P6 YES. Passes.
- AN: P1 YES (K wall 0.9806, near by 0.0015; T CPU 0.9831, near by 0.0019);
  P2, P3 YES; P4 YES (closures, and 1.95 and 2.91 million `basicNew`
  objects); P5 YES (1.002, 1.002); P6 YES. Passes.
- ANB: P1 YES (K wall 0.9556, by 0.026; K CPU 0.9767 near by 0.0080); P2,
  P3 YES; P4 YES (B: 79 and 93 blocks added); P5 YES (0.992, 1.000); P6 YES.
  Passes.
- The default: the lowest median wall clock on K is ANB. The fewest-switches
  comparison: A and AN each lie outside the bound of ANB on K (wall
  |A/ANB - 1| 0.0258 and |AN/ANB - 1| 0.0261 against 0.0180; CPU 0.0187
  and 0.0182 against 0.0154), each 0.0078 and 0.0081 past K wall's bound,
  so change 3's second block (within 0.005) is not run. The near clauses
  are A's and AN's P1 and ANB's P1 on K's CPU; read the other way none
  changes the default (ANB passes P1 on K's wall clock by 0.026), so no
  second block is run for them. No row's bound came from an outlier
  (range/2 at most 0.018 on the cost rows): every cost clause could have
  read NO. The twins against the start: every row inside its bound (K
  wall 1.0027, K CPU 1.0050, T 0.9971 and 0.9935).
- **The default the rule names: ANB.** f9dbb16 turns the three on
  (`NativeJitConfig.allocFormsByDefault`, `allocPrimsByDefault`,
  `blocksWithMethodByDefault` true), with the tests that read them
  (`theDefaultsAndTheFlags`, the blocks' default test, the exec forms'
  runtime that counts VT_EXEC's closures sets the allocation forms off) and
  `jit-default`'s check (each summary must say the allocation forms and
  the primitives on, a closure and a `basicNew` object made in compiled
  code, the blocks on and one added; `check-tier-test` has a fixture with
  the forms off and one with the blocks off, each failing the check: 282
  checks, `gates/check-tier-test.txt`). That commit's release `kajo`,
  launched once on K with no switch set (`rule/flip-K.err`): 268 passed,
  `jitAllocForms 1`, `jitAllocPrims 1`, `jitBlocks 1`, 3 534 458 closures
  and 958 822 `basicNew` objects made in compiled code, 80 blocks added.
- Reported: compiled code's bytes and the compile thread's CPU over the
  twins' 1.017 and 1.023 (A), 1.021 and 1.023 (AN), 1.046 and 1.046 (ANB)
  on K. The micro kernels: a closure made in compiled code 0.49 of the
  twins' wall clock, `basicNew` and `basicNew:` of an Array 0.65 to 0.67;
  `basicNew:` of a String (a bytes class, left to `k_prim`) 1.068 with the
  primitives on: the activation's frame and its checks before it leaves
  (the disassembly above), a cost of the bytes case, which step 1 left
  unbuilt.
- **The collectors beside the twins**: on K and T the medians of the
  summary's pauses (47, 47), scavenges (0) and full collections (0) and
  `collections` (39, 40) are the same in every arm and the start; on C1x
  to C3x scavenges, stalls, fallbacks and full collections are 0 in every
  arm. `kajo test` prints no young-collection, stall or fallback count of
  its own (its summary line has `pauses`, `scavenges`, `full`,
  `collections`); those of K and T are not read (not met).

### On the final code commit (f9dbb16)

- **The disassembly diff** (`disasm/final/list.txt`, 15:17; the start's
  tree against f9dbb16's, `-enable-testing` release builds): 430 functions
  compared, 426 the same, `interpret` (1543 lines) among them; 4 differ:
  `nativeExecCounted`, `nativeSendSlowCounted` and `nativePrimitiveCounted`
  (the counted wrappers, in the interface only with `KAJO_JIT_TALLY=1`:
  step 1's split) and `Interpreter.init(image:)` (the worker's new last
  field, `Worker.part4`); 2 unpaired (`nativeAllocSplitExec`,
  `nativeAllocSplitPrim`, the split itself). The plain wrappers the
  interface holds by default are all the same.
- **The A/B** (`ab-control/` the start against itself, a local clone at
  45d468b; `ab-head/` the start against f9dbb16's tree, the defaults on;
  `ab-control/run.sh`, 15:16 to 15:32): interpreted at 1 worker the head
  reads 0.996 to 1.005 (the control 0.991 to 1.005), at 8 workers 0.965 to
  1.052 (the control 0.957 to 1.089), instructions 0.999 to 1.005; the loop
  at 32 mod 64 on both sides of both runs. Under `--jit hot` with the
  switches at their defaults (`ab-*/jit.out`), at 1 worker the head reads
  0.716 on `alloc` (instructions 0.740: closures and `basicNew` in compiled
  code) and 0.971 to 1.016 on the rest, the control 0.983 to 1.006; two
  rows are past the control by the letter, `arith` 1.016 (cycles 1.000,
  instructions 1.001) and `storeheavy` 1.014 (1.006, 1.000), at equal
  instructions; at 8 workers 0.834 to 1.153 against the control's 0.891 to
  1.148 (`arith` 1.153, instructions 1.133 against the control's own 1.063
  on the same row: the 8-worker spread the prompt names).

### The tier's first run, stopped, and the fault it found

The core tier started at 16:10 on 8780f9f (`check-1-stopped/gates.log`):
`check-tier-test`, `clean-build`, `swift-test-load` (833 s),
`tsan-load` (3661 s), `ios-check`, `arc-check`, `seeded`, `golden`,
`native-golden`, `native-kernel-test` and `native-cc` passed; `native-jit`
hung in its kernel tests under `--jit all` (one `kajo test` at 99.8 percent
of a core for 28 minutes). Reproduced by hand with H's binary and the
switches spelled out (`runs/hang/`): all three on and the allocation forms
alone hang, the primitives alone and the blocks alone pass, and with
`--verify-level all` the tests before the hang fail with "a block of 1
arguments called with 2", "Integer does not understand #methodClass" and
"undeclared variable 'each'". The cause: the first closure form folded the
block method (the literal's oop in the facts) into the code, but the method
hash (`nativeMethodHash`) covers only `push_lit` and `send` literals, so a
method recompiled from the same source into a reused entry matched the old
code's hash and ran it, and its closures named the old, freed block method.
The tier was stopped at 18:05 (its processes killed by pid; the gate never
ended) and not counted.

The fix (99306a3): the form reads the block method from the frame's
method's literal frame at every closure, as `pushClosure` does
(`METHOD_LITERALS`, two loads through state words), and tests its
`needsHome` at run time (`METHOD_FLAGS`, `MFLAG_NEEDS_HOME`; the `bhome`
line stays as the static refusal). Its test
(`AllocLiteralTests.theBlockLiteralIsReadAtEveryClosureAndItsHomeTested`):
`clv:`'s block literal swapped in a stop for another block method and then
for one with a non-local return; on b2ed9de's form it answers the old
block's 41 where interpreted code answers 42 (`second=83`), and on the fix
42 and, for the block with a home, VT_EXEC. By hand after the fix: the
kernel's tests under `--jit all` with `--verify-level all` 272 of 272
(`runs/hang/fixed-all.out`), `native-jit`'s two scripts rc 0
(`gates/native-jit-fix.txt`), `just ios-check` 0 warnings and `just apps` 0
warnings (`gates/ios-check-2.txt`, 18:14; `apps-2.txt`, 18:16). The code
changed after the rule's block, so the block is run again on 99306a3 with
the rule, the launcher and the reader unchanged (below).

### The rule run again on the fixed form, and the default it names

The first block's default (ANB, f9dbb16) stood on code that then changed
(99306a3), so the block was run again with the rule, the launcher and the
reader unchanged (`rule/run2-header.txt`, 18:17: their hashes as at the
first run; H is now a plain release `kajo` of 99306a3, after the first
defaults' commit, every arm spelling its switches out; S unchanged; `just
ios-check` and `just apps` passed on 99306a3 before it, `gates/ios-check-2.txt`
and `apps-2.txt`). The tries (`ref2.txt`), the block (`run2.txt`, 18:19 to
18:49) and its reading (`read2.txt`):

| row | q | bound | A/T | AN/T | ANB/T | A/start | AN/start | ANB/start | T/start |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| K | wall | 0.0163 | 0.9784 | 0.9716 | 0.9541 | 0.9880 | 0.9811 | 0.9634 | 1.0098 |
| K | CPU | 0.0198 | 0.9927 | 0.9878 | 0.9756 | 1.0052 | 1.0002 | 0.9878 | 1.0125 |
| T | wall | 0.0150 | 0.9940 | 0.9936 | 0.9898 | 0.9914 | 0.9911 | 0.9872 | 0.9974 |
| T | CPU | 0.0163 | 0.9974 | 0.9947 | 0.9912 | 0.9948 | 0.9921 | 0.9886 | 0.9974 |
| C1x | wall | 0.0150 | 0.9994 | 0.9993 | 0.9997 | 1.0001 | 1.0000 | 1.0005 | 1.0007 |
| C2x | wall | 0.0150 | 1.0018 | 1.0000 | 0.9993 | 1.0005 | 0.9987 | 0.9980 | 0.9987 |
| C3x | wall | 0.0150 | 0.9968 | 0.9987 | 0.9963 | 0.9953 | 0.9972 | 0.9948 | 0.9985 |
| M:closure (reported) | wall | 0.0150 | 0.5244 | 0.5355 | 0.5231 | | | | |
| M:basicNew (reported) | wall | 0.0286 | 0.9932 | 0.6591 | 0.6619 | | | | |
| M:basicNewString (reported) | wall | 0.0275 | 1.0074 | 1.0606 | 1.0711 | | | | |

- A, AN and ANB each pass P1 to P6 (P1 on K's wall clock: 0.9784, 0.9716,
  0.9541 under 0.9837; P2 and P3 none over, C1x and C2x controls; P4 3.75
  and 5.41 million closures, 1.95 and 2.91 million `basicNew` objects, 80
  and 93 blocks added; P5 within 1.010 of the twins; P6 every launch).
  No clause near. The twins against the start inside every bound (K wall
  1.0098 against 1.0163, K CPU 1.0125 against 1.0198).
- Lowest median wall clock on K: ANB. Fewest switches: A lies outside
  ANB's bound on K's wall clock (0.0255 against 0.0163, 0.0092 past it); AN
  lies outside it by 0.0021 (|AN/ANB - 1| = 0.0184 against 0.0163), inside
  on K's CPU (0.0125 against 0.0198) and on T (0.0039 and 0.0035): within
  0.005 of the bound, so change 3's second block of the same arms and rows
  was run (`run3.txt`, 18:50 to 19:16; a `lghub_updater` and `lghub_agent`
  of the owner's at 10 to 13 percent of a core beside it at its end) and
  the comparison decided on the two blocks pooled, 18 launches an arm:
  |AN/ANB - 1| = 0.0159 on K's wall clock against the pooled bound 0.0326
  (the pooled twins' range/2; `read2-pooled.txt`). AN is within ANB's bound
  on K and T in the wall clock and the CPU.
- **The default the rule names: AN** (the allocation forms and the
  primitives on, part 3's blocks with their method off). The reader's own
  verdict line in `read2-pooled.txt` still says ANB: it joins the pooled
  comparison to the first block's K-wall clause where change 3 says the
  pooled comparison decides that clause alone; the clause is read here by
  hand from the reader's own numbers, and the reader was not changed
  (the rule asks it unchanged for a block run again). The second block
  read alone (`read3.txt`) passes ANB only, its twins spreading 0.0327 on
  K's wall clock; it decides nothing alone under change 3.
- bccf07e turns the blocks off again (`blocksWithMethodByDefault` false),
  with the blocks' default test and `jit-default`'s check (the blocks'
  clauses out; `check-tier-test` 281 checks, `gates/check-tier-test-2.txt`).
  That commit's release `kajo` on K with no switch set
  (`rule/flip2-K.err`): 268 passed, `jitAllocForms 1`, `jitAllocPrims 1`,
  `jitBlocks 0`, 3 709 159 closures and 956 265 `basicNew` objects made in
  compiled code.
- The collectors beside the twins (`read2.txt`): K and T pauses 47 and 47,
  scavenges 0, full collections 0, `collections` 39 and 40 in every arm and
  the start; C1x to C3x scavenges, stalls, fallbacks and full collections 0.
  Compiled code and the compile thread's CPU over the twins' on K: 1.031
  and 1.029 (A), 1.026 and 1.021 (AN), 1.050 and 1.036 (ANB).

### By hand on the final code commit (bccf07e)

`gates/final/byhand.log` and its files (each names bccf07e; started 19:19):

- **The disassembly diff** (`disasm/final-2/list.txt`, 19:21): 430
  functions compared, 426 the same, `interpret` (1543 lines) among them; 4
  differ, the same four as on f9dbb16 (the three counted wrappers, step
  1's split, by hand only; `Interpreter.init(image:)`, the worker's new
  last field); 2 unpaired (the split's two functions).
- **`kajo aot`'s objects** (`runs/aot/aot-cmp-2.txt`, 19:23): against the
  start's, 3.7, 12.7 and 12.2 million bytes differ in the three
  configurations; the scratch build with the interface version 8 and
  without this part's 24 constants (`runs/aot/hprime2.diff`) gives 0 bytes
  different in each. `scripts/native-sends.txt` and `native-cc`'s ceiling
  are not touched by this part.
- **The A/B of the head** (`ab-head-2/`, 19:29 and 19:31; the control of
  15:16 kept, the start being the same): interpreted at 1 worker 0.966 to
  1.008 at instructions 1.000 against the control's 0.991 to 1.005, so
  three rows past it by the letter: `alloc` 0.966 (faster; cycles 0.985),
  `arith` 1.008 and `st-closures` 1.008 (cycles 1.001 and 1.007); at 8
  workers 0.934 to 1.069 against 0.957 to 1.089. The loop at 32 mod 64 on
  both sides. Under `--jit hot` with the defaults: at 1 worker `alloc` 0.709
  (instructions 0.740), the rest 0.985 to 1.025 against the control's
  0.983 to 1.006: `ivars` 1.025 (instructions 1.009, cycles 1.013) and
  `storeheavy` 1.017 (instructions 1.000, cycles 0.997) past it; at 8
  workers 0.848 to 1.057 against 0.891 to 1.148. `ivars`' extra
  instructions are not read (not met).
- `lower-test` rc 0, `just model-check` rc 0, `just seeded` rc 0 (with
  stdin from `/dev/null`), `native-late`, `native-memory` and the
  `native-jit` gate's two scripts rc 0 (19:31 to 19:42); the new and
  changed suites in a release build passed (`release-new.txt`, 19:44) and
  under ThreadSanitizer beside twelve loops 19 tests in 7 suites passed,
  no report, 12 of 12 alive (`tsan-new.txt`, 19:51).

### The tier, four runs

Four runs of the core tier were started; the last is the one that
counts.

1. **16:10 on 8780f9f, stopped.** `native-jit` hung under `--jit all`: the
   fault above (a freed block method run by a folded closure literal). Its
   gates up to `native-cc` had passed; the run was stopped at 18:05 and is
   kept in `check-1-stopped/`. Not counted.
2. **20:17 on 5b2cb69 (code bccf07e), interrupted.** `check-tier-test`,
   `clean-build` and `swift-test-load` ended rc 0; `tsan-load` started at
   20:32:57 and was killed from outside at about 21:16 when the build
   agent's session ended on an expired login (the tier was a child of the
   session). Kept in `check-2-interrupted/`; no gate of it is counted.
3. **21:20 on 5b2cb69, `failed=1` in 10 987 s** (`check/gates.log`;
   started detached, in a session of its own, its pid in
   `check/tier.pid`). Every gate passed but `new-check` (152 s): the
   distribution's macOS frameworks, built optimized by Xcode 27.3's
   compiler, had one warning, `NativeInterface.swift:575:35: will never be
   executed` (the foreign-value count of step 1's by-hand tally: a nested
   function that bumped a captured count; `dist.sh` fails on any warning).
   PATH's toolchain (`swift build`, `just ios-check`) and `just apps` see
   no warning there. The fault is this part's own, so it was fixed and the
   tier run again, as the prompt says.
4. **00:34 on 9b52647, `failed=0` in 11 290 s** (`check-2/gates.log`, the
   last line `2026-12-16 03:42:53 9b52647 check-tier done core failed=0
   11290s`; Xcode 27.3/27C47 at the start and the end, no
   `xcode-changed=`). 9b52647 writes the count as a plain loop and is the
   final code commit; before the tier `just new-check` by hand passed on it
   (`gates/fix-new-check/new-check.txt`, 00:24 to 00:31, rc 0, every
   product 0 warnings), `just ios-check` 0 warnings
   (`gates/fix-new-check/ios-check.txt`), the step 1 and closure suites
   passed, and the disassembly diff (`disasm/final-3/list.txt`,
   `gates/fix-new-check/disasm.txt`, 00:32 to 00:34) reads as on bccf07e:
   430 compared, 426 the same with `interpret` among them, the same 4
   differ, the same 2 unpaired. The function changed is by hand only (in
   the counted wrappers, which the interface holds only under
   `KAJO_JIT_TALLY=1`), so the rule's blocks and the defaults are not
   touched; the other checks by hand stand on bccf07e.

Xcode 27.3's device components were installed by the owner at 17:12 EET,
inside the first run's `tsan-load`; runs 3 and 4 started after it, so
every gate of theirs that calls Xcode (`ios-check`, `apps`, `new-check`,
`matrix-mac`, `matrix-iphone`) ran after the install. `matrix-iphone`
builds again and passes in both: run 4 reads 159 rows, 0 launches failed,
0 checksums not ok, 5 rows missing 3578 frames, 0 fallbacks (the iPhone
ring under `young=stw` 2 and 1 frames of 1200, the three `hog` rows with
the budget off 1192 each, as that control always does); run 3 read 6
rows and 3581 frames the same way. `matrix-mac` in run 4: 159 rows, 0
failed, 6 rows missing 3586 frames (the ring under `young=stw` 5, 2 and 1;
the three `hog` rows), 0 fallbacks.

Gate times of run 4 against part 3's tier (`../v3/check/gates.log`):
`swift-test-load` 795 s (727), `tsan-load` 3709 s (3564), `arc-check` 112 s
(59), `seeded` 146 s (44: its release build from cold; its tests took 41
s), `test-release` 168 s (253), `soak` 262 s (335), `linux` 1774 s (1618),
`new-check` 396 s (396), `matrix-iphone` 912 s (66, the build failure),
the whole 11 290 s (10 125). The random shard grew with this part's suite
(14 configurations). Test counts in the shards: 760 VM tests in 42
suites, 252 compiler tests in 51, 43 tools tests in 6, and the random
shard's 15 and the two of the phase that talks to a target, all passed,
plain and under the loaded sanitizer. The margins table
(`check-2/margins.md`) has one THIN and no PAST: `marker.cycleDone`, 2.4 of
3.0 s in `swift-test-load` (`markingCompletesPromptlyAfterIdling`'s plain
bound; run 3 read 0.71 of 5.0 for the same name, from the other caller),
a marking test this part does not touch; read once, not run again. The
tier's A/B (`check-2/ab.txt`, interpreted): every row's instructions
1.000 or 1.001, times 0.977 to 1.031 (`storeheavy` at 8 workers 1.031,
cycles 1.009), the loop at 32 mod 64 on both sides.

## The main session's check of part 4

2026-12-15 and 16, under a rule written before the agent started
(`~/kajo-scratch/inlining/v4/verify/rule.txt`, with its time). The files
are under `~/kajo-scratch/inlining/v4/verify/`.

- **The allocation beside the VM's.** `F::alloc_young` read whole beside
  `placeYoungIfRoom`, `placeYoung` and `initializeObject`: the same three
  tests, unsigned and in the same order; a nil `young` pointer is the
  VM's call; every load lies before the first store; the stores are the
  nursery's top, the stash's next, the back reference, the body, the
  header and last the state word, with no call and no poll between.
- **The words' readers and writers.** A grep of the main session's own
  over every writer of `top`, `end`, `fastLimit`, the stash and `young`,
  and of the class formats: each is in the agent's two tables and none
  runs beside a running owner.
- **The closure's values.** The form's test is the insertion barrier's
  own; for an immediate, an old object and one young in this nursery the
  barrier functions do nothing to a fresh young holder.
- **`basicNew` and `basicNew:`** beside `primBasicNew`: every check in its
  order, every refusal to `k_prim`.
- **The fault's siblings.** Every literal the lowering folds, listed: a
  `push_lit`, a send's selector, and an inlined callee's `push_lit`, whose
  hash is a dependency of the group. Each is covered by the hash.
- **Read against the brief's Tests list**, the items built narrower are
  all said in "What is not met".
- **Runs of its own** (`w4.sh`, `w4-log.txt`): `just model-check` 98 tests;
  the part's suites and their neighbours in a debug build, 83 tests in 18
  suites and 1 in the compiler bundle (`v7-suites.txt`); the lowering of
  8780f9f, with the block literal folded, under the head's test: fails,
  `second=83` (`v7-old-form.txt`); the kernel's 272 tests under `--jit hot`
  and `--jit all` with `--verify-level all`, `verifies=2152` each; the
  lowering's tests 35 of 35; `scripts/check-tier-test.sh` 281 checks.
- **The disassembly diff** (`z8/out/list.txt`, 45d468b against 9b52647):
  430 functions compared, 426 the same, `interpret` among them; the same
  four differ and the same two are unpaired as the agent has it.
- **The rule.** The file's hash is the one noted before the agent started;
  `just ios-check` and `just apps` ran before the second block. A reader
  of the main session's own (`rd4.py`, `pool4.py`) gives the agent's ratios
  to four digits in the three blocks and the pooled comparison. Found
  there: the bound is half the launches' range, so pooling widened it from
  0.0163 to 0.0326; the fault is the rule's, which the main session wrote.
- **Launches of its own** (`z4.py`, `z4.txt`; the head's release `kajo`
  built by `w4.sh`, the start's from the agent's `rule/S`; K, three
  launches an arm, rotated): the default with nothing set says
  `jitAllocForms=1 jitAllocPrims=1 jitBlocks=0` and reads 0.977 of the
  start's wall clock and 0.989 of its CPU; with the blocks 0.959 and
  0.987; the switches off 1.002 and 1.000. Step 1's prices repeated on the
  start's code: a closure 395.3 and 394.8 instructions an iteration over
  the base (the agent's 394.5), `basicNew` 446.1 and 445.6 (445.7); on the
  head 97 and 228.
- **A number of the hand-back that does not hold**: 6.7 million calls into
  the VM left on K. The agent's own tally (`step4/tally-K-AN.err`) adds up
  to 11.1 million, 16.5 with the switches off (`tally-K-off.err`).
- **The tier from its files** (`check-2/`): `failed=0` on 9b52647, every
  gate `leftover=0`, Xcode 27.3/27C47 at its start and end; `test-release`
  168 s against 253 because its build took 53 s where the run before took
  158; one THIN margin (`marker.cycleDone`, 2.4 of 3.0 s) and no PAST; the
  A/B's 1-worker rows 0.997 to 1.005, the loop at 32 mod 64 on both sides.
- **The doc and the tree.** The agent's hunks are in part 4's own
  sections; the brief above them is unchanged; no process and no container
  of the agent's alive; the tree clean; no token and no environment dump
  in a kept file.

Not verified: the agent's sanitizer, Linux and seeded runs by hand (read,
not repeated); the development tests by launches of the main session's
own; why the new code with its switches off read 0.8 percent more CPU than
the start in the rule's blocks; `ivars`' extra instructions under the JIT.
