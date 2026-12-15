# Model: publishing and unbinding native code under running workers

Written and run 2026-12-08 by the main session, for
`docs/modules/native-tier-core.md`, before any line of the module.
`models/Sources/NativeTierModel/NativeTier.swift`,
`models/Tests/NativeTierModelTests/` (`cd models && swift test --filter
NativeTier`: 11 tests, 5 s; 12 since the module's part 1 added
`codeEpochOutsideWrappers`, 6 s). It is a model of the protocol as the brief
proposes it; no production code exists yet, so the step table's right
column is the proposal and the module's part 1 reads it against the code
it writes. "Results" below says what the model found.

## What it models

Two workers, one publisher, one stopper, over one method M (and, in the
configurations that need it, a second method M2 that takes M's entry
after M is freed).

| Step | Production (as proposed in the brief) |
|---|---|
| request | a pending root on M; its hash remembered; the method epoch read |
| write unit | resume entries, then the group record, plain stores |
| enter | the publisher becomes a participant |
| recheck | epoch changed since the request: hash again, drop on mismatch |
| publish group | `line.group`, sequentially consistent |
| publish activate | `line.activate`, sequentially consistent |
| leave | bound list gains M; the root is released; participation ends |
| send | a worker reads `line.activate`; non-zero: it enters native code and its frame now names M |
| return | a worker in a callee of M reads `line.group` of M, then `rx`, then the resume entry |
| poll | a worker interpreting M reads `line.group`; non-zero: it reads `rx` and the resume entry and switches |
| mark | a worker writes a resume index of M into a callee's frame |
| forward stop | the stopper, world stopped: M forwarded, both words cleared, epoch bumped |
| death stop | the stopper, world stopped, final mark: M unmarked and not on any frame: both words cleared, M leaves the bound list |
| retire | the unit's count reaches 0: its range is retired |
| reuse | after every worker parked once: the range and the entry may be given out again |

Memory: ModelKit's store buffers for every plain store, as the relocation
and interning models use them. A stop empties every participant's buffer
(a parked worker has passed a context switch). The publisher's buffer is
emptied by a stop **only while it is a participant**.

## Claims

1. **No torn line.** A worker whose frame entered M's native code finds a
   non-zero `group` for M at every later return and resume, until M's
   frame is gone.
2. **Whole before findable.** A worker that reads a non-zero `group`
   reads the group record's and the resume entries' final values.
3. **Code matches the method.** A non-zero line's group was compiled from
   the method the entry holds now.
4. **Nothing runs freed code.** No worker enters, returns into, resumes
   in or is still inside a unit whose range has been given out again. (A
   frame's marker is a flag and names nothing of a unit: read in the
   code on 2026-12-08, `returnSlow` and `nativeResume`.)
5. **An entry is clean when reused.** A new object never gets an entry
   whose line is non-zero.
6. Liveness: with no stop pending, every request ends published or
   dropped.

## Switches (each on by default, off in one test that must find its claim)

| Switch off | Claim expected to break |
|---|---|
| `groupBeforeActivate` (store `activate` first) | 1, or none: a frame that finds `group` empty continues interpreted, as an unbound frame does today. If none, claim 1 is not a safety claim and the doc says so |
| `seqCstPublish` (plain stores) | 1 or 2, under store buffers only; the control shows none under sequential consistency |
| `unitBeforeLine` (line published before the unit's stores) | 2 |
| `publisherParticipates` | 3 (a forward stop between recheck and publish) |
| `recheckAfterEpoch` | 3 |
| `recheckAlways` (a configuration, not a rule: the hash is compared at every publication and no epoch word exists) | none expected; then the method epoch is not needed |
| `rootUntilBound` (no pending root during the request) | 3 and 5 (M dies, M2 takes the entry, the line is written) |
| `weakBoundList` clears at death (off: the line survives M) | 5 |
| `epochBeforeReuse` | 4 |
| `deathNeedsNoFrame` (off: the death stop may free a method a frame names; a modelling control that the model sees frames) | 4 |
| `codeEpochOutsideWrappers` (added in part 1; off: module 6's epoch, stored at every poll and park inside wrappers too, every pause freeing) | 4 |
| `weakRequest` (added in part 2b of the compiling module; a configuration, not a rule: off is the old form, where `rootUntilBound` decides) | none, with the root: the old form is the control |
| `deathClearsRequest` (part 2b) | 4 (the publisher reads a freed entry) |
| `forwardRewritesRequest` (part 2b) | 3, the brief said; the model finds 4 (below) |
| `readRequestInside` (part 2b; off: the publisher reads the request's entry before it becomes a participant) | 3 or 4 |
| `factsInside` (part 2c of the compiling module; off: the compile thread reads a method's facts, its request entry and then the entry's bytes, outside a participation) | 4 |
| `compileThread` (part 2c; a configuration, not a rule: off is the vehicle's form, units fixed at the bind) | none |

## Configurations

- `publishOnly`: W1 sends M in a loop, W2 returns into M and polls in M,
  the publisher publishes once.
- `publishAndForward`: the same with one forward stop at any point.
- `publishAndDie`: M becomes unreachable at any point after the request;
  a death stop; M2 allocated afterwards; a second request for M2.
- `twoUnits`: M in unit A calls a method in unit B; A is retired while a
  frame of B's method lives and B's method returns into M's frame.
- `insideAtTheStop`: a worker is parked in a wrapper called from one of
  the unit's shared functions when the unit is retired; after the stop it
  runs the rest of that function. With `epochBeforeReuse` off the range
  is given out before it has left.

## Questions the model is asked beyond the claims

- Is participation needed for the whole publication or only for the two
  line stores?
- Does the publisher need its buffer emptied by a fence before it leaves,
  or do the sequentially consistent stores do it?
- Can `line.activate` be dropped, so that a send reads `group` and then
  the activation from the group record (one word published, one more
  dependent load in every native send)? Bound the load's cost first; the
  model only says whether the one-word form removes claim 1's switch.

## As built: what differs from the brief above

- One entry and up to two units, one per publication. `twoUnits` is not a
  configuration: a return into the method's frame reads the same line
  whichever unit the callee is in, which the `return` step is.
  `insideAtTheStop` is not one either: `publishAndForward` holds it (a
  worker inside a wrapper at the forwarding stop).
- No marker is modelled (a flag, claim 4's note).
- The publishing stores are release stores, not sequentially consistent
  ones: nothing in the protocol is a store followed by a load of another
  thread's word, so release is what the model needs. The switch is
  `orderedPublish`.
- Two switches the brief did not name: `leaveIsAFence` and
  `recheckAlways`. `rootUntilBound` off is checked in both forms of the
  comparison.
- The request, the unit's two words, becoming a participant, the
  comparison, each line store and leaving are one step each; a send is
  two (the load of `activate`, then entering), a return two (the load of
  `group`, then the unit's words).

## Results (2026-12-08, `~/kajo-scratch/cranelift-tier/runs/run-1.txt`)

Every claim holds in every interleaving of the three configurations,
under the store-buffer model, under sequential consistency and with the
comparison made only when the method epoch moved:

| Configuration | States | Transitions | Longest trace | Under sequential consistency |
|---|--:|--:|--:|--:|
| `publishOnly` | 17 597 | 62 572 | 29 | 9 904 states |
| `publishAndForward` | 508 116 | 2 168 097 | 41 | 110 463 |
| `publishAndDie` | 109 012 | 401 677 | 45 | 58 710 |

Each rule off finds its claim broken:

| Rule off | Found | In |
|---|---|---|
| `groupBeforeActivate` | claim 1, and no other claim | `publishOnly` |
| `orderedPublish` | claim 2; nothing under sequential consistency | `publishOnly` |
| `unitBeforeLine` | claim 2 | `publishOnly` |
| `publisherParticipates` | claim 3 | `publishAndForward` |
| `recheck` | claim 3 | `publishAndForward` |
| `rootUntilBound` | claim 4 (the publisher reads a freed entry); with the comparison only when the epoch moved, claim 3 (the dead method's code on the entry's next method) | `publishAndDie` |
| `weakBoundList` | claim 5 | `publishAndDie` |
| `epochBeforeReuse` | claim 4 (a worker returns from the VM into a shared function whose range was given out) | `publishAndForward` |
| `deathNeedsNoFrame` | claim 4 (a frame runs a freed method) | `publishAndDie` |
| `leaveIsAFence` | claim 3; nothing under sequential consistency | `publishAndForward` |
| `codeEpochOutsideWrappers` (added by the module's part 1) | claim 4 (the retirement stop frees the range under a worker parked inside a wrapper the unit's shared function called) | `publishAndForward` |
| `deathClearsRequest` (part 2b of the compiling module) | claim 4 (the publisher reads the dead method's freed entry) | `publishAndDie` |
| `forwardRewritesRequest` (part 2b) | claim 4 (the publisher reads the forwarded method's own entry, which the forward freed); not claim 3 | `publishAndForward` |
| `readRequestInside` (part 2b) | claim 4 in both (a death, or a forward, between the read and the participation) | `publishAndDie`, `publishAndForward` |

What the model found that the brief left open:

1. **The order of the two line stores is not a safety rule.** With
   `activate` first the only claim broken is claim 1, and claim 1 is not
   safety: the frame goes on interpreted, as an unbound frame does today.
   `group` first costs nothing and keeps a frame native, so it stays, as a
   choice.
2. **Leaving participation must empty the publisher's store buffer.** A
   line store still buffered when the publisher leaves can land after a
   stop emptied the line: the forwarded method then runs the old method's
   code (the trace is in the run's file, 15 steps). Under sequential
   consistency the fault is absent, so it is the store buffer. Part 1 of
   the module reads what leaving a blocking region executes and shows a
   full fence there, or adds one.
3. **Participation is needed from the comparison to leaving, and no
   longer.** The unit's words are written outside it.
4. **The method epoch adds nothing while the request holds a root.** With
   the comparison at every publication and with it only when the epoch
   moved, the explorer reaches the same states (508 116 and 109 012).
   They differ only without the root, where the epoch form is the one
   that puts a dead method's code on the entry's next method. So the
   comparison is made always and the epoch word is not built, unless the
   hash turns out to cost more than starting position 8 expects.
5. **Release stores are enough** for the line; the brief said
   sequentially consistent.

## Part 1 of the module: the steps against the code (2026-12-08, at d3b3f08)

Read by the build agent of `docs/modules/native-tier-core.md`'s part 1.
"Today" is the code at the starting commit; "parts 2 and 3" is what the
module writes. Lines are at d3b3f08.

| Step | Today (file:line) | Parts 2 and 3 | Words read or written |
|---|---|---|---|
| request | nothing: binding is `bindNative` in `VM.init` before any worker runs (`Native/NativeBinding.swift:167-208`, `Workers/VM.swift:77-86`) | a request queue; the pending root is `registerPending` / `unregisterPending` (`Processes/External.swift:279`, `:298`), held from the facts' read to `leave`; the hash is `nativeMethodHash` (`Native/NativeLayout.swift:178`) | the method's bytecodes and literals (read) |
| write unit | the module's own tables, written by the linker or the JIT before `bindNative` (`lower/src/lib.rs:1879-1945`) | a unit registry; a range `[base, base + n)` of the one resume table reserved before the code is made; the group records (`KGroup`, 56 bytes) | the resume entries of the range and the group records (plain stores) |
| enter | `enterVM` (`Workers/Safepoint.swift:14-36`) for workers, the young collector (`YoungCollection/Owner.swift:164`) and the marker (`Relocation/RelocationHost.swift:126`) | the publisher enters as they do, with a `Worker` of its own outside the worker table | `SafepointState.active` under the safepoint mutex; module 6's epoch word (`epochEnter`) |
| recheck | nothing | `nativeMethodHash` again under participation, compared with the request's | the method's bytes (read) |
| publish group | `line + 8`, a plain store in `bindNative` (`NativeBinding.swift:198`) | a release store (an atomic word or `VMWord`) | `line.group` |
| publish activate | `line + 0`, a plain store before `group` today (`NativeBinding.swift:197`) | a release store, after `group` (a choice, not a rule) | `line.activate` |
| leave | nothing | the bound list gains the method; `unregisterPending`; `leaveVM` (`Safepoint.swift:40-55`), whose last ordering operation is `pthread_mutex_unlock` of the safepoint mutex, a release paired with every stopper's lock of it (`stopWorld`, `Safepoint.swift:160-193`); the model's `leaveIsAFence` is that pair | the bound list; `SafepointState.active` |
| send | the generated send's `ld(line, 0)` (`lower/src/lib.rs:1045-1053`), `k_send` (`:1460-1471`), `k_send_rest` (`:1510-1533`) | unchanged | `line.activate` |
| return | the generated return (`lower/src/lib.rs:949-989`): the caller's `line + 8`, `rx[pc]`, then the resume entry through the module's own `kajo_resume` (`resume_entry`, `:991-1000`); `nativeResume` (`Native/NativeInterface.swift:50-68`) through `native.module + ModuleOffset.resume` | one resume table for the process, its address one load from the worker's state (`W_RESUME`, position 3); also in the primitive activation (`:1617-1631`) and `k_block_fallback` (`:1552-1568`), which index their own unit's table with the caller's index | `line.group`, then `rx`, then the entry |
| poll | `pollSlow` (`Workers/Poll.swift:95`) calls `interpreterLeavesForNative` (`NativeInterface.swift:407-418`) when `native.table` is set, which reads the line through `nativeResume` | the table exists from the VM's start (position 4) | `line.group` |
| calls the VM from its frame | every `vt` call of the shared functions and of the primitive activation (item 4 of the module doc) | unchanged | none of the line |
| returns from the VM | `nativeContinue` (`NativeInterface.swift:85-108`) reads the line again through `nativeResume` for every wrapper but `nativePollSend`, `nativePollJump`, `nativeLookup` and the three store wrappers, which answer without reading it (a live frame of a method of the same unit keeps it, item 4) | unchanged | `line.group` |
| forward stop | `becomeForward` (`ObjectMemory/Become.swift:49-115`), its only caller the redefine primitive (`ObjectModel/LiveClasses.swift:627`), empties the line (`ObjectMemory.unbindNative`, `NativeBinding.swift:239-243`, called at `Become.swift:104`) | also the unit's count of live groups; retirement at 0 | both line words, the unit's count |
| death stop | nothing: a bound method is a root (`NativeBinding.swift:199`) | the bound list as a weak list after the weak slots in `runFinalMark` (`Marking/FinalMark.swift:154-173`), tested by `isUnmarkedSnapshotEntry` (`Marking/Marker.swift:27`) | both line words, the bound list, the unit's count |
| retire | nothing | in the stop that empties the unit's last line | the unit's state |
| reuse | nothing | after a code epoch: every worker has passed a point with no unit's code under it on its C stack. Not module 6's epoch (`Relocation/Epoch.swift`), which `pollSlow` and `park` store inside wrappers (`Poll.swift:23`, `Safepoint.swift:61`) and under which every pause frees (`Epoch.swift:1-10`); the switch `codeEpochOutsideWrappers` off is that epoch and finds claim 4 | a code epoch word per worker (new) |

What the reading found that the model does not hold:

- `kajo_enter` (`lower/src/lib.rs:1857-1875`) is the driver's trampoline,
  called with an ordinary call from `drive` (`NativeInterface.swift:380-385`)
  and on the worker's C stack for the whole of a native run, every wrapper
  call included. It is unit code today. With several units it must be code
  no retirement frees (the VM's own, or a unit kept for good), or no epoch
  of any form covers it.
- The model's worker calls the VM only from a frame of the method. A
  primitive method's activation (`kn_A`, VT_INVOKE), `k_overflow` (no room
  for the callee's frame yet) and `k_block_fallback` call the VM with no
  frame of the method whose unit they are in; a forward or a death can then
  retire that unit while the worker is inside the wrapper. The model's
  `publishAndForward` allows a forward with a frame alive, so it reaches the
  same shape (a worker inside a retired unit's function at the stop); the
  code epoch covers both.

## Part 2 of the module: the steps as built (2026-12-08)

Built by the build agent of the module's part 2 from the starting commit
5efe47d; lines at the commit that adds this section. The protocol as built
is the model's: no step, order or switch differs, so the model's code and
tests are unchanged and its run is the check (`cd models && swift test
--filter NativeTier`, part 2's run in "Part 2 as built" of the module doc).

| Step | As built (file:line) | Words |
|---|---|---|
| request | `bindNative` (`Native/NativeBinding.swift:227`): at the VM's start every method whose hash a unit has gets a pending root (`registerPending`, `:292`), held from the hash's read to its publication | a pending slot |
| write unit | `registerUnits` (`Native/NativeUnits.swift:161`): the unit's `KResume` entries copied into its range of the one table with plain stores (`writeUnitEntries`, `:155`), then `NativeUnitsShared.live` with a releasing store (a `VMWord`); before the publisher enters | the range's entries; `live` |
| enter | `publishNext` (`NativeUnits.swift:197`) calls `enterVM` with the publisher's own worker (index workerCount + 2, outside the worker table: no epoch word, no rounds) (`:209`) | `SafepointState.active` |
| recheck | `nativeMethodHash` of the pending root's value, compared with the group's hash at every publication (`:215`); a mismatch leaves, releases the root and counts `nativeRequestsDropped` (`:218-219`). A forwarding stop rewrites the pending root (`forwardPendingRoots`, `Processes/External.swift:317`, called by the redefine primitive, `ObjectModel/LiveClasses.swift:632`), so the comparison sees the new method | the method's bytes |
| publish group | a releasing store of `line.group` (`atomicWord`, `:226`) | `line.group` |
| publish activate | a releasing store of `line.activate` (`:227`) | `line.activate` |
| leave | the bound list gains the method, its pending root now the list's (`:229`); `leaveVM` (`:232`); no fence added | the bound list |
| send | unchanged (generated code) | `line.activate` |
| return | the generated return reads the table's address from the worker (`W_RESUME`; `resume_entry`, `lower/src/lib.rs:1024`), as do the primitive activation and `k_block_fallback`; `nativeResume` reads `NativeWorkerState.resume` (`Native/NativeInterface.swift:64`); Swift readers load `line.group` acquiring (`nativeGroup`, `NativeBinding.swift:362`) | `line.group`, then `rx`, then the entry |
| poll | unchanged; with late binding the side table exists from the VM's start (part 1's position 4) | `line.group` |
| forward stop | `becomeForward` empties both words with relaxed atomic stores (`ObjectMemory.unbindNative`, `NativeBinding.swift:379`); the pending roots follow the forward | both line words |
| death, retire, reuse | part 3 | |

The verifier at every stop (`verifyNativeAtStop`, `NativeUnits.swift:290`,
called from `stopWorld` when the stop verifiers are on) checks claims 2, 3
and the line's integrity on the bound list at every stop: every non-empty
bound line names a group of a registered unit, the group its own
publication wrote, with that group's `activate`, on an entry that holds a
CompiledMethod whose hash is the group's; and every native marker in a
Process's stack is an index of a registered unit's range.

## Part 3 of the module: the steps as built (2026-12-09)

Built by the build agent of the module's part 3 from the starting commit
bf06a67. The model's code and tests are unchanged: every switch part 3
turns into code keeps the meaning the model gives it, and one step of the
code is below the model's grain (the last row). Its run is the check
(`cd models && swift test --filter NativeTier`, part 3's run in "Part 3 as
built" of the module doc).

| Step or switch | As built (file, function) | Words |
|---|---|---|
| `weakBoundList` (the death stop empties a dead method's line) | `nativeDeathPass` (`Native/NativeRetirement.swift`): in the final mark's stop after its commit point and its weak slots (`nativeDeathsAtFinalMark`, called from `runFinalMark`, `Marking/FinalMark.swift`), by the snapshot's own test (`isUnmarkedSnapshotEntry`); and in the stop-the-world collector's mark after its weak slots (`ObjectMemory.mark`, `ObjectMemory/Collector.swift`, through `CollectorState.nativeDeaths`). A published method's pending root goes at publication (`publishNext`, `Native/NativeUnits.swift`): a late-bound method is no root. The broken variant `nativeDeathKeepsLine` is the switch off | both line words (relaxed atomic stores, world stopped), the bound list, `NativeUnitLife.groups` |
| `deathNeedsNoFrame` (a control: no frame runs a dead method) | the death is the collector's, which marks every frame's method; with the stop verifiers on, `verifyNoFrameOfDead` walks every Process's frames after each death pass | none |
| `epochBeforeReuse` | `serviceRetired` (the publisher): a retired unit's range is given to its next generation, or left to the trap, only when every worker's code epoch word is quiescent or past the retirement's E (`smallestCodeEpochWord`, acquiring loads). The broken variant `nativeReuseWithoutCodeEpoch` is the switch off | `NativeUnitLife.state`, the workers' words |
| `codeEpochOutsideWrappers` | a word per worker of the table (`NativeBinding.codeEpochWords`), stored only in `drive` (`Native/NativeInterface.swift`): E (acquire) then the word (release) just before the native entry (`codeEpochEnterNative`), quiescent (release) just after it returns (`codeEpochLeaveNative`). A worker has a unit's code on its C stack exactly between the two, so the poll, the park, `enterVM` and `leaveVM` of an interpreting worker need no store (its word is quiescent there), and no wrapper stores it. The broken variant `nativeReuseOnStopEpoch` is the switch off (module 6's rule: every pause frees) | the worker's word, `NativeBinding.codeEpochNow` |
| retire | `retireUnit`, in the stop whose unbind emptied the unit's last line (`unbindBound`): E recorded and bumped, the trap written over the unit's range of the one resume table, the state `retired`, the publisher woken. Never unit 0 (the trampoline's), never without a publisher (a bind at start) | `NativeUnitLife.state`, `retiredAt`, the range's entries |
| reuse | `serviceRetired`: inside participation (the publisher's `enterVM`), the next generation's entries written whole over the range, then its state `registered` (a releasing store), then the retired unit's state `released`; outside it again, the requests that waited for the range ready again; the reuse recorded for the verifier at the next stop. Outside participation a stop between the entries and the state read the range as neither the trap's nor a registered unit's (the Linux gate, first form) | the range's entries, the next unit's state |
| a worker that never leaves native code | while a reuse waits, `codeEpochWanted` holds the retirement's E; the native poll wrappers (`nativePollJump`, `nativePollSend`) send a worker whose word is at or below it back to the driver at its next native poll (`nativeEpochWanted`), which stores its word anew and enters again | `NativeBinding.codeEpochWanted` (relaxed) |
| the unit's state under participation (below the model's grain) | `publishNext`: after `enterVM`, the publisher reads its unit's state again and defers the request when a stop retired the unit since it chose it. The model gives each publication a unit of its own, so a publication into a unit that retired meanwhile cannot arise in it; the argument is the hash comparison's (no stop falls between the check and the line stores, the publisher being a participant). Shown by `aPublicationIntoAUnitThatRetiredMeanwhileGoesToItsNextGeneration`; no broken variant | `NativeUnitLife.state` |
| where a request made at run time goes (the vehicle's policy, below the model's grain) | `resolve`: into the range's holder, unless a later generation exists and the holder has live groups, in which case it waits for the next generation; a holder with no live group never retires (retirement is decided at a stop's unbind), so it takes the request (the Linux gate, first form: requests waited for good) | `NativeUnitLife.groups` (relaxed) |

The model's epoch is stored at "a point outside wrappers" and its worker
reaches such a point when its frame returns; the code's word is quiescent
whenever the worker is outside native code, which is the same set of
points. `enterVM`'s "0 first, then the epoch" (module 6's rule, which the
brief named) is not needed: the relocator reads epoch words concurrently
with a worker's entry, but a retirement happens only in a stop and a
native entry cannot straddle one (no poll between the line's load, the
word's store and the call), so a worker that entered before the stop
stored its word before the stop, and the publisher, which learned of the
retirement through the unit's state that the stop wrote, sees that word.

## Part 3's follow-up: two retirements in one pass (2026-12-09)

The code read the workers' code epoch words once per pass of
`serviceRetired`, at its first retired unit, and judged every later unit
of the pass by that reading; a unit a stop retired after the reading was
given out under a worker that had entered its code in between (shown by
`aUnitRetiredDuringThePublishersPassIsJudgedByWordsReadAfterIt` on 0110a25
with only the test's hook added). The words are read for each unit now,
after the acquiring load of its state.

This is outside the model's grain, for two reasons, and the model's code
and tests are unchanged. The model holds one method, so at most one unit
retires in a run (a forward or a death of M), and no pass can see two
retirements. And its reuse is one atomic step that reads `needs` and gives
the range out together: no reading exists that a stop could make stale.
Modelling the fault needs a second bound method that can die or be
forwarded (a second retirement), a reading step apart from the give-out
step with a stop allowed between, and `needs` kept per retirement (the
model's one vector is reset by every `retire`). That is not a small change
to a model whose state space is already the third configuration's; it is
left, and the forcing test and the verifier's check at the reuse (the
words read again inside the publisher's participation) hold the rule.

| Step | As built (file, function) | Words |
|---|---|---|
| reuse, the decision | `serviceRetired` (`Native/NativeRetirement.swift`): for each unit whose state reads `retired` (acquiring), `smallestCodeEpochWord` then, never a reading from an earlier unit; the broken variant `nativeReuseOneReading` is the one reading | `NativeUnitLife.state`, the workers' words |
| reuse, the verifier's reading | inside the publisher's participation, at the reuse: the words again, recorded with the reuse (`NativeReuse.wordAtReuse`); the next stop fails a reuse whose word was at or below the retirement's E | the workers' words |

Why one reading per unit after its state is late enough: the stop that
retired the unit stored `retired` with a releasing store while every
worker was parked. A worker that entered native code before that stop
stored its word before parking (no poll lies between the load of E, the
word's store and the call), and its park and the stop's release order
that store before the state's store. The publisher's acquiring load of
the state then makes the word (or a later one) visible to the reading
that follows. A worker that enters after the stop loads E past the
retirement's. So a reading after the state's load sees every worker that
can have the unit's code on its stack.

## Limits, said now

- The instruction cache is not modelled. Reuse of code addresses rests on
  the epoch and on `sys_icache_invalidate`; ThreadSanitizer sees neither.
- Address dependency between a reader's loads is assumed, as in the
  relocation model; the brief's part 1 reads the instructions.
- One method and one publisher. Two publishers for one method are
  excluded by the request queue, which the model does not hold.
- The premise of the epoch is an input, not a result: that a worker a
  stop found inside a unit's shared function reaches no poll before it
  has left the unit. The model's worker reads the line again right after
  the wrapper. Part 1 reads the thirteen shared functions for it.
- Dropping `line.activate` (a send reading `group` and the activation
  from the group record) is not modelled.
- A dead method's entry is reused at once; the VM's own epoch for entries
  is not in the model.

## Part 2b of the compiling module: a request that does not keep its method (2026-12-10)

Written by part 2b's build agent of `docs/modules/native-tier-compile.md`
("The machinery after part 2a"), before any code of the part's step 2.
Run: `~/kajo-scratch/native-tier-compile/part2b/runs/model/run-1.txt`
(`swift test -c release --filter NativeTier`, 16 tests, 11 s) and
`model-check-1.txt` (`just model-check`, five suites, 74 tests, 60 s).

What changed in the model. A request holds no root: `State.req` is its
entry of a weak list and names the method (1, or 2 after a forward that
rewrote it, or 3, the method that took the entry after a death), 0 when
none or cleared. The death stop clears a dead method's entry
(`deathClearsRequest`); the forwarding stop rewrites an entry that names
the forwarded method to the method it forwards to
(`forwardRewritesRequest`); the publisher reads the entry inside the
participation in which it compares and publishes (`readRequestInside`; off,
a step `take` reads it before `enter`). The forwarded method's own entry F
is modelled now: the forward frees it, and another object may take it (a
step of its own, in every form). The publisher, reading the entry: a
cleared one is dropped as dead; one that leads to a freed entry is claim
4; one that leads to another object (F taken, or the entry taken by
method 3) is dropped by the comparison, and published without one is
claim 3. The old form (`weakRequest` off: a pending root from the request
to the publication when `rootUntilBound`) is kept as a configuration, the
control.

| Configuration | States, weak request (the default) | The old form, a root | Under sequential consistency (weak) |
|---|--:|--:|--:|
| `publishOnly` | 17 597 | 17 597 | 9 904 |
| `publishAndForward` | 998 635 | 998 635 | 211 022 |
| `publishAndDie` | 323 182 | 109 012 | 85 074 |

Every claim holds in every interleaving of the three configurations in the
weak form, under the store-buffer model, under sequential consistency and
with the comparison made only when the method epoch moved; the old form
holds them too. `publishAndForward` has 998 635 states where it had 508 116
because F and its reuse are modelled now, in both forms.

Found:

1. **A forward reaches the same states with a weak request as with a root.**
   The weak entry that the forward rewrites is what the rewritten pending
   root was. Only a death differs (323 182 against 109 012 states): the
   method can die under a weak request, and the clear is what keeps the
   claims.
2. **The forward's rule off breaks claim 4, not claim 3.** The brief
   expected claim 3; the entry left names the forwarded method, whose own
   entry the forward freed, so the publisher's read is of a freed entry
   (the trace: request, unit written, forward, enter, read; 6 steps). The
   hash comparison would drop the request if the entry had been taken by
   another object first, but the read itself is the fault.
3. **The publisher's read outside participation breaks claim 4 in both
   configurations** (a death or a forward between the read and the
   participation).
4. **A weak request needs nothing more**: no epoch, no second comparison.
   The clear at the death and the rewrite at the forward, both in stops,
   and the read inside participation, which no stop can split, are the
   whole rule. The method epoch stays unneeded: the epoch form reaches the
   same states as the comparison at every publication in each
   configuration.
5. The death's rule off reaches the same 288 836 states as the old form
   with no root at all: an entry that is not cleared is no better than no
   rule.

The steps against the code, as part 2b builds them (`Native/NativeUnits.swift`
and `Native/NativeRetirement.swift`; the section "Part 2b as built" of the
module doc has the files' state):

| Step or switch | Code |
|---|---|
| request | `NativeRequestList`, a list of the binding beside the queue under `requestLock`: a slot holds the method's oop, 0 when cleared; `NativeRequest.slot` names it. Made at the bind (before any worker runs) and at an install (`nativeRequestAtInstall`, in its stop or inside the VM) |
| `deathClearsRequest` | `nativeDeathPass`, in the stop that decides death (the final mark's after its commit, the stop-the-world collector's mark): every slot whose method is dead is cleared, with the bound list. The broken variant `nativeDeathLeavesRequest` |
| `forwardRewritesRequest` | `forwardPendingRoots` (the redefine primitive's and the seam's forwarding stop) rewrites every slot that names a forwarded method, as it rewrites the pending roots. The broken variant `nativeForwardLeavesRequest` |
| `readRequestInside` | `publishNext` reads the slot after `enterVM`; a cleared slot is dropped (`nativeRequestsDead`); the hook's point `requested` gets the slot's value, read under the lock for the test to compare, which the publisher never uses. The broken variant `nativeRequestReadOutside` reads it before `enterVM` |
| leave | the slot is freed with the request (published, dropped, or no unit) |


## Part 2c of the compiling module: the compile thread (2026-12-10)

`docs/modules/native-tier-compile.md`, "Part 2c: the compile thread",
step 1. The compile thread is the publisher and the compiler: a request
names a method only, and the unit that will hold its group is made after
the request, at run time. What the model gains, as the configuration
`compileThread` (off is the module files' form, which keeps its states):

| Step | The compile thread |
|---|---|
| request | a weak entry names the method; no unit, no hash, no group yet |
| facts enter | the publisher becomes a participant (`factsInside`) |
| facts slot | it reads the request's entry (the method it names) |
| facts read | it reads that entry's bytes: cleared, the request is dropped as dead; another object, dropped; freed, claim 4 |
| facts leave | it leaves to lower |
| lower | the next unit slot (never used again) and a span of the resume table: the first free span, else the high-water mark |
| write unit | the group record (the unit's own memory, kept until the VM's end) and the resume entry into the unit's span |
| enter, recheck, publish, leave | as before (the request's entry read again inside, the hash compared again) |
| drop at the recheck | a unit with no published group gives its span back at once, the trap over it by the publisher's own store: no line ever named the unit |
| retire, release | the span goes back to the allocator after the code epoch (`epochBeforeReuse`); the code and the record stay |

A worker that enters or resumes in a unit now also reads the resume entry
of the unit's span and checks that it names that unit: a span a later
unit took names the later unit (claim 4).

Item 7 of part 1 expected no new step for units made at run time. The
model has five, all the compile thread's own (the facts' four and the
lower step); the steps the workers and the stops take are unchanged, and
so is every rule they lean on. The span's reuse is the old range's reuse
with a later unit as its taker.

### Results (`~/kajo-scratch/native-tier-compile/part2c/runs/model-compile-2.txt`, `model-check-1.txt`)

Every claim holds in each configuration with the compile thread, under
the store-buffer model and under sequential consistency:

| Configuration | States | Transitions | Longest trace | Under sequential consistency |
|---|--:|--:|--:|--:|
| `compileOnly` | 19 472 | 68 497 | 34 | 11 779 states |
| `compileAndForward` | 633 032 | 2 796 436 | 54 | 245 049 |
| `compileAndDie` | 246 329 | 924 226 | 55 | 110 281 |

The configurations without the compile thread keep their counts
(`publishAndForward` 998 635 states, `publishAndDie` 323 182,
`publishOnly` 17 597). A later unit takes a span a retired or never
published unit gave back in 210 012 states of `compileAndForward` and
68 661 of `compileAndDie` (the probe `witnessSpanReuse` counts them as
its witnesses), with no violation.

Each rule the compile thread leans on, off, finds its claim with units
made at run time:

| Rule off | Found | In |
|---|---|---|
| `unitBeforeLine` | claim 2 (a worker resumes in the unit before its words were written) | `compileOnly` |
| `epochBeforeReuse` | claim 4 (a worker returns from the VM into the retired unit's shared function after its span was given out) | `compileAndForward` |
| `readRequestInside` | claim 4 (the publisher reads a freed entry) | `compileAndDie`, `compileAndForward` |
| `factsInside` (new) | claim 4 (the compile thread reads the facts of an entry that was freed: a death between the slot's read and the bytes') | `compileAndDie`, `compileAndForward` |
| `recheck` | claim 3 (a worker resumes in code compiled from the method before its forward) | `compileAndForward` |

With `epochBeforeReuse` off, `compileAndDie` finds nothing, as
`publishAndDie` did: a death needs no frame of the method, so no worker
is inside the unit it retires.

What the model says for the code:

1. **The facts are read inside one participation, slot and bytes both.**
   A death and the entry's free between the two reads is claim 4; the
   comparison at publication does not cover it, because the fault is the
   read itself.
2. **The hash compared again at publication stays.** The facts are read
   long before the publication (a batch is lowered in between), and a
   forward in between is claim 3 without it.
3. **A unit none of whose groups was published needs no code epoch.** Its
   span goes back at once; the claims hold with it (no line named it).
4. **A span given to a later unit is safe under the same code epoch**: a
   retired unit's span is the old range, and the later unit is its next
   holder. Nothing more is needed (no epoch of its own, no second word).

## Part 3a of the compiling module: requests from workers, the interpreter's entry, two groups (2026-12-11)

`docs/modules/native-tier-compile.md`, "Part 3a: what is hot, and the
interpreter's entry", steps 0d and 1, written by part 3a's build agent
before any code of its steps 2 and 3. Run:
`~/kajo-scratch/native-tier-compile/part3a/runs/model-hot-1.txt` and
`model-all-1.txt` (`swift test -c release --filter NativeTier`, 29 tests in
seven suites, 9 s; `just model-check` 87 tests in five runs, rc 0, `model-check-1.txt`).

What the model gains, as three configuration switches off by default (the
earlier configurations keep their state counts: `publishOnly` 17 597,
`publishAndForward` 998 635, `publishAndDie` 323 182, `compileOnly` 19 472,
`compileAndForward` 633 032, `compileAndDie` 246 329):

| Step | Production (part 3a) |
|---|---|
| a worker asks (`workerRequests`) | a worker, at a budget check whose frame's method has no line, or where native code leaves for an unbound method, takes a slot of the requests' weak list under `requestLock` and queues it (no stop: the worker is a participant). It reads the line first (empty) and asks once; a second worker may ask for the same method, a second slot queued behind the first |
| the publisher takes it | the compile thread takes the queued request; the facts and the publication as part 2c's, and a request whose method is bound by then is dropped (`dropAlreadyBound`), at the facts' read and again at the comparison |
| the interpreter's entry (`interpreterEntry`) | an interpreted send's miss and the driver's `nativeResume` read `group` of the line; then the unit's words, as a return or a resume reads them, and the frame runs the unit's code from pc 0. No poll lies between the read and the entry (`entryWithoutStop`) |
| two groups (`twoGroups`, step 0d) | one batch makes one unit holding the method's group and a second method N's (N has its own line and is never forwarded); the two are published one participation each, the method's first; a forward of the method between them unbinds its group and retires the unit when its count falls to none; N's publication reads the unit's state inside its participation and sends N's request to a later batch when it reads `retired` (`publishReadsUnitState`). A last worker sends N once, after a poll |

The new configurations: `hotAndForward` and `hotAndDie` (part 2c's
`compileAndForward` and `compileAndDie` with requests made by two workers
and the interpreter's entry at their sends), `twoGroupsAndForward` (one
worker of the method, N's worker, one batch of the two groups, a forward
at any point).

### Results

Every claim holds in each new configuration, under the store-buffer model
and under sequential consistency:

| Configuration | States | Transitions | Longest trace | Under sequential consistency |
|---|--:|--:|--:|--:|
| `hotAndForward` | 1 089 510 | 4 636 662 | 56 | 525 626 states |
| `hotAndDie` | 553 571 | 2 055 993 | 57 | 306 965 |
| `twoGroupsAndForward` | 23 663 | 91 907 | 39 | 9 230 |

The new states are reached (the probe `witnessAskedTwice`): a request for a
method bound already is taken and dropped in 32 272 states of
`hotAndForward` and 17 316 of `hotAndDie`; N's group and the method's are
bound in one unit in 1 250 states of `twoGroupsAndForward`.

Each rule off:

| Rule off | Found | In |
|---|---|---|
| `requestHasSlot` (a worker's request a raw method id across stops) | claim 4: the compile thread reads the facts of a freed entry | `hotAndDie`, `hotAndForward` |
| `entryWithoutStop` (a stop between the entry's read of the line and the entry) | claim 3: the worker enters the unit of the method before its forward | `hotAndForward` |
| `publishReadsUnitState` (N published into the unit a forward retired: part 2c's `jitPublishIntoRetired`) | claim 4: the unit's span goes back after the code epoch and N's worker enters N's group there | `twoGroupsAndForward` |
| `dropAlreadyBound` (a request for a bound method published again, over the line, into a second unit) | none (866 273 and 1 643 789 states) | `hotAndDie`, `hotAndForward` |

What the model says for the code:

1. **A request a worker makes is a slot, as an install's is.** A raw oop
   in the queue across a stop is claim 4 in both configurations: the stop
   that kills or forwards the method does not see it. The worker takes the
   slot inside its participation, so no stop falls between its read of
   the line and the slot.
2. **The method asked for twice is not a safety rule.** Publishing a bound
   method again into a second unit breaks no claim: the line names the
   second unit, whose code is the method's, and the first unit keeps one
   live group no line names, so it never retires (a unit and its span
   leaked, which no claim of the model counts). The code drops such a
   request at the facts' read and at the comparison, and a batch lowers a
   method once; that is for the memory, not for safety.
3. **The entry needs only the rule every entry has: no stop between the
   read of the line and the entry.** The interpreter's entry is the
   model's resume step taken from an interpreted send: the line's `group`,
   the unit's words, the frame at pc 0. The decision's read in the miss
   is not trusted; the driver's `nativeResume` reads the line again before
   it enters, and nothing between that read and the call polls. With a
   stop allowed there, a forward makes the worker run the old method's
   code (claim 3).
4. **Step 0d's two groups fit**: 23 663 states with the forward, and the
   mid-batch retirement is found by claim 4 when N's publication does not
   read the unit's state. The model's unit can hold two groups only in
   that configuration; the other configurations keep one group a unit.

Not modelled: the interpreter's lookup cache. A method bound while a
worker holds it in its cache is activated interpreted until the worker
flushes it (a lost entry, not a fault: the frame is the method's own); the
flush after a publication is a matter of speed, held by a test and a
counter in the code, not by a claim. Ticks and thresholds are below the
model's grain: they decide when a worker asks, and the model lets a worker
ask at any send.

## Part 1a of inlined sends: a group that names a second method (2026-12-13)

`docs/modules/inlined-sends.md`, "Part 1a: the protocol", written by part
1a's build agent before any protocol code. Run:
`~/kajo-scratch/inlining/v1/part1a/model/dep-2.txt` (the new suites alone,
`swift test -c release --filter Dependency`, 6 tests, 5 s) and
`model-check-1.txt` (`just model-check`, 93 tests in five runs, 70 s, rc
0). The earlier configurations keep their state counts (`publishOnly`
17 597, `publishAndForward` 998 635, `publishAndDie` 323 182,
`compileOnly` 19 472, `compileAndForward` 633 032, `compileAndDie`
246 329, `hotAndForward` 1 089 510, `hotAndDie` 553 571,
`twoGroupsAndForward` 23 663): everything new sits behind the
configuration switch `dependency`, off by default.

| Step | Production (part 1a) |
|---|---|
| the facts' read (`dependency`) | the publisher reads D's slot with M's facts; a live D (or the method D was forwarded to: the slot follows a forward) is compiled in; a cleared slot (D dead) compiles nothing for D, the send stays plain |
| the group record | M's bytes and what was compiled for D, in one word |
| D's inlined body | a worker inside the unit runs D's body at any step between polls (no stop can fall there); claim 3 widens: only for the content of D's entry that was compiled in |
| the poll | the wrapper is a poll as the code has it: with no stop since the call its "go on" reads no line; after a stop it reads its frame's line (`pollRechecksAfterStop`; off: the code before part 1a, no read after a stop either) |
| D's forward (`depForward`) | a stop: D's entry holds other bytes; every bound group that names D is unbound in that stop (`depForwardUnbinds`), its line emptied, its unit retired at no live group |
| D's death (`depMayDie`, `depReuse`) | the program drops D, a final mark's stop finds it dead and unbinds every bound group that names D (`depDeathUnbinds`); then another method may take D's entry (claim 5 covers it: no bound group names D then) |
| the publication | inside its participation it reads D's slot again and drops the request when it no longer names what was compiled (`publishChecksDeps`) |

The new configurations: `depAndForward` and `depAndDie` (the vehicle's
publisher, two workers of rounds 2 and 1, two requests), and
`depCompileAndForward` and `depCompileAndDie` (the same with the compile
thread's form). M is never forwarded and never dies in them.

### Results

Every claim holds in each new configuration, under the store-buffer model
and under sequential consistency:

| Configuration | States | Transitions | Longest trace | Under sequential consistency |
|---|--:|--:|--:|--:|
| `depAndForward` | 342 300 | 1 477 893 | 41 | 91 494 states |
| `depAndDie` | 684 600 | 3 232 161 | 43 | 182 988 |
| `depCompileAndForward` | 245 890 | 969 952 | 51 | 104 680 |
| `depCompileAndDie` | 491 780 | 2 145 161 | 53 | 209 360 |

The new states are reached (the probe `witnessDepUnbind`): a group is
unbound for D while a worker's frame had entered it in 21 590 states of
`depAndForward`, 43 180 of `depAndDie`, 23 890 of `depCompileAndForward`
and 47 780 of `depCompileAndDie`.

Each rule off:

| Rule off | Found | In |
|---|---|---|
| `pollRechecksAfterStop` (the code before part 1a: a poll's "go on" reads no line after a stop) | claim 3: the worker runs D's body inlined after D was forwarded or died and the stop unbound M's group | all four |
| `depForwardUnbinds` | claim 3: a worker enters M's unit compiled with D's old content | `depAndForward`, `depCompileAndForward` |
| `depDeathUnbinds` | claim 3 (a worker enters M's unit compiled with a dead D) and claim 5 (another method takes D's entry while a bound group names D) | `depAndDie`, `depCompileAndDie` |
| `publishChecksDeps` | claim 3 (a group compiled with D before its forward or death is bound after it), and claim 5 in the death configurations | all four |

What the model says for the code:

1. **The poll reads its frame's line after a stop, and only then.** With
   no stop since the call nothing can have emptied the line, so the
   present fast "go on" stays; after a stop (`goOn.stops` moved) the poll
   must read the line and leave when it is empty. Without it the rules at
   the stop are not enough: the worker that was parked at the poll is
   already inside the unit and runs D's stale body.
2. **Unbinding for a dependency is the same unbinding as M's own**: the
   line emptied in the stop, the group's unit counted down and retired at
   none, the code epoch before its range is given out. No new protocol
   for the range.
3. **The publication's check of D is needed even with both stop rules**:
   a stop that forwards or kills D before the publication finds no bound
   group to unbind.
4. **A dead D's slot is read as "no dependency"**, not as a dependency to
   check: the compile thread never names a dead method.

What a configuration cannot show: one dependency per group and one group
per unit; D has no frame of its own (an interpreted send of D is outside
the model) and D is either forwarded or dies, never both in one run; M is
never forwarded or dead in the dependency configurations (those are the
earlier configurations' claims, and the code unbinds for either through
the one function); two groups naming the same D are one group here.

## Part 1b of inlined sends, step 0: the rule at the other wrappers (2026-12-14)

`docs/modules/inlined-sends.md`, "Part 1b as revised after part 1a", step
0, item 1 (decision 115's finding), written by part 1b's build agent
before any code of the item. Run:
`~/kajo-scratch/inlining/v1/part1b/model/wrapper-1.txt` (the new suite
alone, 3 tests, 17 s) and `model-check-1.txt` (`just model-check`, 96
tests in five runs, 71 s, rc 0). The earlier configurations keep their
state counts: everything new sits behind the configuration switch
`wrapperGoesOnInline`, off by default.

| Step | Production (part 1b, step 0) |
|---|---|
| a wrapper's return (`wrapperGoesOnInline`) | `nativeContinue` as the code has it: with no stop since the call the worker goes on (the early answer); after a stop it reads its frame's line, leaves when it is empty, and goes on in the unit it is in when it names any group (it does not resume through the group the line names) |
| M's second publication | already in the dependency configurations: a second request is taken whenever M is not bound, so M is published again after a stop unbound its group for D |
| the publication (`republishAfterCodeEpoch`) | inside its participation: if M's group was unbound for a dependency at a stop and a worker that was not done at that stop has not passed a point outside native code since (the code epoch), the request is deferred: the publisher leaves and takes it again later |

The new configurations are the four dependency configurations with the
switch on: `depWrapperAndForward`, `depWrapperAndDie`,
`depCompileWrapperAndForward`, `depCompileWrapperAndDie`.

### Results

Every claim holds in each new configuration, under the store-buffer model
and under sequential consistency:

| Configuration | States | Transitions | Longest trace | Under sequential consistency |
|---|--:|--:|--:|--:|
| `depWrapperAndForward` | 296 444 | 1 305 353 | 41 | 65 557 states |
| `depWrapperAndDie` | 592 888 | 2 861 403 | 43 | 131 114 |
| `depCompileWrapperAndForward` | 200 034 | 797 412 | 51 | 78 743 |
| `depCompileWrapperAndDie` | 400 068 | 1 774 403 | 53 | 157 486 |

Each rule off:

| Rule off | Found | In |
|---|---|---|
| `republishAfterCodeEpoch` | claim 3: a worker inside a wrapper at the stop that unbound M's group for D returns after M's second publication, finds the line naming the new unit, goes on in the old one and runs D's inlined body for D's old content (`wrapper-1.txt`, 27 steps) | all four |
| `pollRechecksAfterStop` | claim 3, as in part 1a | all four |

What the model says for the code:

1. **The rule is at the publication, not in `nativeContinue`.** A
   republication that waits for the code epoch leaves every wrapper's
   "go on inline" right: after the unbinding stop the line stays empty
   until the worker has left native code, so a wrapper that reads it
   finds it empty and leaves.
2. **The poll's broader rule of part 1a (leave also when any group was
   unbound since the worker last looked) is a second net once this rule
   is in.** With `wrapperGoesOnInline` every wrapper, the polls among
   them, goes on in its unit when the line names a group, which is the
   poll without that counter, and no claim breaks. The poll's read of the
   line after a stop is still needed (`pollRechecksAfterStop` off finds
   claim 3 in all four): that read is the "line empty" half.
3. The wait is a deferral, not a block: the publisher leaves its
   participation, so stops go on while it waits.

What a configuration cannot show: one dependency per group and one group
per unit, as in part 1a; the unbinding by the test seam
(`VM.unbindNativeForTest`), which the code treats as a dependency's; a
wrapper that is a primitive's early answer ("go on" with no stop since
the call) is the no-stop branch, which reads nothing in either form.

## Part 3 of inlined sends, step 4: a block added to a batch (2026-12-15)

`docs/modules/inlined-sends.md`, "Part 3", step 4, written by part 3's
build agent before the step's code. When the compile thread reads a
method's facts it adds the block methods of its literal frame to the same
batch; no worker asked for them. Part 3a's N (`twoGroups`) is such a member
already (a second group in the method's unit, published in a participation
of its own) but never dies. What the model gains, as the configuration
switch `blockAdded` (with `twoGroups`; off by default, so every earlier
configuration keeps its states) and the rule `addedHasSlot`:

| Step | Production (part 3, step 4) |
|---|---|
| N added | at the method's facts' read (`P reads method 1's facts and adds N`), inside the facts' participation, N reachable from the method's literal frame: `compileBatch` takes a slot of the requests' weak list for it (`takeRequestSlot`) |
| N dies | a stop of its own, once N's worker is done and before N is bound: the death pass clears the slot (`nativeDeathPass`) |
| N's publication | reads N's slot inside N's participation (`requestMethod` in `publishCompiled`): cleared, N is dropped (`nativeRequestsDead`) |
| `addedHasSlot` off | N is held by its raw id (the code's broken variant `jitBlocksAddedRaw`): nothing clears it and the publisher publishes a freed entry |

Run: `~/kajo-scratch/inlining/v3/step4/model-1.txt` (`swift test -c release`,
the new suite and part 3a's). `blockAddedAndForward` (part 3a's
`twoGroupsAndForward` with `blockAdded`): 29 934 states, 115 693
transitions, no violation under the store-buffer model; 11 065 states under
sequential consistency, none. `twoGroupsAndForward` keeps its 23 663. With
`addedHasSlot` off the explorer finds claim 4 (the publisher publishes N, an
added block whose entry was freed). So an added block needs exactly a
request's rule, a slot of the weak list read inside the publication's
participation, and no other: it is alive when it is added (read from a
live method's literal frame inside the facts' participation), which is the
one point where it differs from a request.
