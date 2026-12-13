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
  request); exactly one method among them is the guess. Up to four
  guesses travel as weak slots of the request (fixed room, no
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
