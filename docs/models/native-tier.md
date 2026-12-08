# Model: publishing and unbinding native code under running workers

Written and run 2026-12-08 by the main session, for
`docs/modules/native-tier-core.md`, before any line of the module.
`models/Sources/NativeTierModel/NativeTier.swift`,
`models/Tests/NativeTierModelTests/` (`cd models && swift test --filter
NativeTier`: 11 tests, 5 s). It is a model of the protocol as the brief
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
