# Typing on an idle Mac under the hot JIT

The module after the image save path (decision 110). Briefed by the main
session on 2026-12-13 from a reader's facts
(`~/kajo-scratch/typing-idle/facts.md`, 159 facts, each with its file and
line; numbers in brackets below are its facts). Part 1 measures and builds
only what is needed to see; what it finds is fixed in a part of its own.

## Why

The Kajo app carries the compiler and does not run the hot JIT by default
(decisions 108 and 109). The one clause of the default's rule that showed
a cost: typing in the scripted session on an otherwise idle Mac missed
71.0 frames of 1384 under the JIT against 56.5 interpreted, with the main
thread 2 percent busy and the process using less CPU under the JIT.
Decision 109 recorded the cause as not known and asked for the frame gaps'
times beside the compile thread's batches.

## What the facts already say

Read before any launch; three of them change the question.

- The idle row is not idle. `startTyping:` selects a class, the browser
  sends a `diagnostics` request, and that starts the type checker's check
  of the whole image on a background worker at priority 0 [52 to 56]. The
  interpreted launches used 7.4 s of CPU in an 11.5 s window [62]. Under
  the JIT the background workers entered compiled code 2.2 to 2.7 million
  times and 482 to 503 methods were lowered in the window; beside the
  storm 81 to 85 [62, 63]. So "typing idle under the JIT" is typing while
  the type checker is being compiled beside it.
- The misses are in the typing window and they are two-frame gaps.
  `typing_missed` reads 34 to 45 interpreted and 52 to 57 under the JIT;
  outside the typing window the two arms miss the same (14 to 27 against
  14 to 19) [158]. No field says when a gap fell [16, 17].
- A key's colouring is about 1 ms slower under the JIT in these rows:
  `colour_p50_ms` 0.84 to 1.56 interpreted against 1.88 to 2.39, and equal
  (0.80 to 0.84) beside the storm; in part A's rows 0.60 to 0.71 against
  1.98 to 2.64 [158, 159]. Neither reading of step 3 tabulated the field.
  With the typing interval walking through the frame, the share of keys
  whose handling crosses a refresh grows with the handling's length, so
  the missed frames are probably this millisecond counted another way.
  That is a reading, not shown.

So the question is narrower than decision 109 put it: why does the main
worker take about a millisecond longer to colour one key when another
worker's code is being compiled?

Candidates, none shown, each with what would show it:

1. Lookups after a flush. Every publication bumps a word; a worker behind
   it clears both its lookup caches at its next budget check, once however
   many publications it missed [97 to 99]. The main worker flushed 49 to
   63 times in the window idle [104]; interpreted, one stop flushes once.
   Shown by: lookup misses and flushes a key.
2. Sends that miss by design. With the entry on, a bound method with no
   primitive is never put in the interpreter's cache: every interpreted
   send to one misses, goes through `doesNotUnderstand`'s path and is
   entered or declined [103, 105 to 107]. The main worker declined 70 000
   to 152 000 entries and entered 190 000 to 317 000 in the window [113].
   Shown by: declines by reason and entries a key, and instructions a key.
3. The safepoint mutex. A batch that publishes n methods is 1 + n
   participations, each taking the mutex two or three times, each with a
   QoS raise and restore [80, 81]; the main worker takes it twice a turn
   and twice in `checkStuck` [92]. Shown by: `safepointContended` and the
   turn's enter and leave waits a key.
4. The clock. The same instructions on a slower core or a lower clock:
   the CPU on efficiency cores reads 551 to 589 ms interpreted and 717 to
   852 ms under the JIT [158]. Shown by: the main thread's cycles and
   instructions a key (its clock and IPC), which core kind it ran on.
5. Something process-wide a compile does: an instruction-cache
   invalidation a compile, the write-access toggle (per thread) [120,
   121]. Shown by: keys whose handling overlaps a compile against keys
   that do not.

## Step 0

- 0a. `mode=devsession` and `mode=scenario` hold no activity against App
  Nap [37], though AGENTS.md says measurement modes do. Say whether the
  reader is right; if so hold one from the mode's start, and show the
  interpreted typing row before and after (six launches each, in launch
  order).
- 0b. Nothing from decision 110: the two things it left (a token for the
  host's own save, a progress word for the long byte primitives) are core
  changes and wait for the next core module.

## Part 1: see a key

Built in `Sources/KajoShellCore`, `Sources/KajoApp` and
`Sources/KajoVM/Shell` only (the Swift tier [152]). No file under a core
directory changes in part 1. Code in `Sources/KajoVM/Shell` is in the
VM's module and may read a worker's counters where they are, as
`ShellInspection.swift` does; if a number cannot be had without a change
under a core directory, say which and leave that number out.

1. A record for each key of a typing launch, kept in memory and written
   after the window as one line a key (a file beside the row, not the
   console): the key's index; `t0`; the times of the event turn's start
   and end, of `setStyles` reaching the host and of the draw; the turn's
   CPU, its enter and leave waits, its slices and whether it was
   preempted; the main thread's cycles and instructions over the key's
   handling (the per-thread counters the shells already read for
   telemetry), so its clock and IPC; the main worker's own counters
   before and after, read on the main thread with no stop (it is worker
   0's own thread): cache flushes, lookup misses, entries at a send and
   at a block, each reason of a decline apart, leaves to the interpreter,
   polls handed to native code; the publication word; and whether a frame
   was missed between this key and the next, with the gap's two
   timestamps.
2. Every frame gap over 1.5 intervals of the window, typing or not, as a
   line with its time and what stood around it: the last turn's kind,
   start and end, the last view call, the key it fell in if any.
3. The compile thread's side without a core change: its CPU read from the
   kernel at each key (the shells read it by the thread's port [115]),
   and `jitLowered` and the groups published read as `jitWindow` reads
   them but with no stop if that is sound (say why it is, or leave it
   out). Batch start and end times need `Native/NativeCompile.swift` and
   are not part 1's.
4. A reader script in the module's scratch directory that makes, for
   each arm: the distribution of a key's colouring time, instructions,
   cycles, clock and each counter's change; the same split by whether a
   flush happened in the key, by whether the compile thread used CPU in
   the key, and by the thread's core kind if it can be read; and the keys
   that missed a frame against those that did not.
5. The arms: interpreted; the hot JIT; the hot JIT with the entry off
   (`KAJO_JIT_ENTRY=0` or its launch argument if one exists); the hot JIT
   with the type checker's first check finished before the typing starts
   (wait for the request's reply, then type: the compile thread idle);
   interpreted with the same wait. Twelve launches an arm, the arms'
   order rotated each round, the typing interval 51.3 ms, what runs
   beside by name at the start and the end.

The rule for reading part 1 is written before the first launch and says,
for each candidate above, which numbers would show it and which would
rule it out, and what "not shown" is. A sixth cause that the records
point at is said as found, with its numbers.

Part 1 ends with a hand-back: the cause or causes with their share of the
millisecond, or "not found" with what was ruled out. It proposes the fix
and does not build it; a fix under `Sources/KajoVM/Native` is a core
change with a brief of its own.

## The default's rule, written again

The rule that decides `DevMode.hotByDefault` ran twice (decisions 108 and
109) and taught four things. The next run uses this text; the build agent
copies it with its time before any launch of that run, which comes after
the fix, not in part 1.

- Arms are interleaved and the order rotated each round; twelve launches
  an arm at least; every value is printed in launch order with its
  position.
- A clause's bound is never tighter than the control arm's own range
  (largest minus smallest of the interpreted launches). The interpreted
  arm against itself is run first, in the same block, and its difference
  is printed beside every clause.
- Anything counted in a window is read beside the window's length. A
  control that falls in two groups (the scripted session beside the storm
  took 4.4 s or 12 s) is said so, and the clause compares launches of the
  same group or is not decided.
- Typing is judged on a key's latency over every key of every launch of
  an arm (colouring and to the draw, p50 and p99) and on the frames
  missed outside the typing window; `typing_missed` is printed as what it
  is, a count that follows the key's handling time.
- First-frame rows leave out, and count, the launches whose
  `did-finish-launching` step is late before any engine code runs (every
  eighth launch in two blocks, whichever engine [150, 151]); the clause
  is read on the rest and on `engine-chosen` to `runtime-made`.
- When the rule reads yes on every clause the default turns on in the
  same module with no further question (the owner, decision 105: "yes it
  should"). When it reads no, the hand-back says which clause and whether
  the clause measured a cost.

## The bar

- Part 1 hands back the cause or causes of the millisecond with each
  one's share, read under the rule written first, or "not found" with
  what was ruled out and what the records could not see.
- Every number of the hand-back can be made again from the kept per-key
  files by the kept reader script.
- An interpreted launch with the records on reads as one with them off:
  the typing row's existing fields, six launches each, in launch order,
  inside each other's range.
- The Swift tier `failed=0` on the final code commit, or its failures
  counted.

## Tests

- The per-key record: a test that types into a fake host and reads the
  records (the count is the keys typed, the times are ordered, the
  counters do not decrease).
- The gap lines: a test with planted timestamps (a two-frame gap, a
  three-frame gap, none).
- Nothing of part 1 may change a row's existing fields: the devsession
  line of the starting commit and of the head name the same fields in the
  same order, the new ones last.

## Gates

The Swift tier on the final code commit (`KAJO_CHECK_OUT` in the module's
scratch directory). `scripts/` unchanged, or the tier tool's row for the
script. Measurements are made on a quiet machine: nothing of Kajo
running, what runs beside by name, the display awake.

## Not in this module

The fix (after part 1); typing beside the storm (no difference was
measured); the scripted session's two modes beside the storm and the
launches late every eighth time, which are named in the rule and
explained by nobody yet; a device.

## Choices this brief builds as recommended

The owner may reverse each.

1. Part 1 changes no core file; the fix is its own part.
2. The default's rule is rewritten by the main session here, before any
   number of its next run exists.
3. The default turns on without asking again if that rule reads yes.
