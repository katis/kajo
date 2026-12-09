# The native tier's core, part 1: the model against the code, and measurements

The next module in the owner's order after the Release module's part 5.
Part 1 of `docs/modules/native-tier-core.md`, built 2026-12-08 by a build
agent in half an hour, verified by the main session from its files.
Starting commit d3b3f08; commits 7923afb (the model and its doc) and
5b4841f (the doc's "Part 1 as measured"). Nothing under `Sources/`,
`lower/`, `Tests/`, `scripts/` or `apps/` changed: every changed build was
a scratch tree, kept as a diff in
`~/kajo-scratch/native-tier-core/patches/`. `just model-check` by hand:
70 tests in five runs, rc 0. No tier was run (below).

Part 1 read the protocol the brief proposed against the code it will
become, and measured the brief's nine starting positions. Seven held, one
was wrong in its list and right in its conclusion, and the reading found
four things the brief had wrong.

## What changes the protocol, said first

1. **The code epoch cannot be module 6's epoch.** The brief said a
   retired unit's range is reused "after an epoch as module 6 has them".
   Module 6 stores its epoch word at every poll slow path and every park,
   and both run inside the VM wrappers that native code calls; and every
   pause frees every pending block. A worker can park in two stops during
   one wrapper call, so that epoch would free a unit's code under a
   worker that is about to return into it. Code needs an epoch of its
   own, stored only where none of a unit's code is on the worker's C
   stack: the driver between native entries, an interpreter poll or park,
   `leaveVM`. The model has the switch `codeEpochOutsideWrappers`; off, it
   is module 6's epoch and the claim "nothing freed is used" fails. The
   main session read the three places in the code (`Poll.swift:24`,
   `Safepoint.swift:61`, `Epoch.swift:1-11`): as said.
2. **The driver's trampoline is unit code under every native frame.**
   `kajo_enter` is made by the lowering in each module and stays on the C
   stack for a whole native run. No epoch covers it. There must be one
   trampoline that no retirement frees.
3. **The resume table has four readers, not two.** Besides the generated
   return and `nativeResume`, a primitive method's activation and
   `k_block_fallback` index their own module's table with the caller's
   index, which is wrong once the caller is in another unit. (The agent's
   doc said five; its list and the lowering's source give four. Corrected
   there.)
4. **A worker can run a unit's code with no frame of the unit's
   methods**: a primitive method's activation inside its wrapper,
   `k_overflow` and `k_block_fallback`. The brief's "a frame keeps the
   unit alive" does not hold there; only the code epoch does.

## The starting positions

| | position | result |
|---|---|---|
| 1 | publication needs no lock and no stop | held (the model) |
| 2 | later loads depend on the first by address | held in all three configurations and in `nativeResume`; the compiler promises none |
| 3 | one resume table costs a return nothing | held. Both forms cost nothing at 1 worker (`fib` 1.007 and 0.998 against a spread of 0.010, instructions 0.992) and are near on one 8-worker row. By the rule, written 8 minutes before the first number: the table's address is one load from the worker's state |
| 4 | the poll's call with nothing bound costs less than the spread | held: every 1-worker row within the spread, four 8-worker rows near, none costs, instructions within 0.0009 |
| 5 | bound methods as a weak list cost the final mark under 0.1 ms | held: 3.4 µs median, 6.9 µs at most, for 3560 methods over 18 final marks |
| 6 | fewer than a thousand methods are replaced in a session | held: 213 replacements in the kernel's tests and the same in the tools' image tests (126 removed, 81 forwarded, 6 replaced), about 155 KiB of code a run that would leak |
| 7 | the method epoch is bumped only by existing stops | its list was wrong: only `becomeForward` changes a method entry's bytes, and its one caller is the redefine primitive. No new stop either way |
| 8 | the method epoch is not needed | held: the hash costs 1.37 µs a method, 0.15 percent of lowering one |
| 9 | the order of the two line stores is not a safety rule | held (the model) |

Leaving participation needs no added fence: `leaveVM` ends with the
unlock of the safepoint mutex, and every stop takes that mutex before it
empties a line. Two conditions follow for part 2: the line stores come
before `leaveVM`, and nothing empties a line outside a stop.

The premise "no path from a wrapper's return to a shared function's end
polls" is false for `k_poll_send` and `k_send_rest`, and harmless there:
a live frame keeps their unit. It holds for the three functions only the
epoch protects.

## Not met and not verified

- **The machine was not quiet.** System indexing took about one core
  through positions 3 and 4 (load 3.5 to 4.7). The rule's spread came
  from two builds of the starting commit in the same run, so the rule
  holds; one control row (`fib` at 8 workers) read 0.946 against itself
  and the decision was read on the 1-worker rows, as the rule says.
- **The leak's bytes are an estimate.** 21 of the 213 replaced methods
  match a group of the kernel's module exactly; the rest are taken at
  the median group of like bytecode length.
- The scripted `devsession` was read, not run (about four replacements a
  session). The Swift `ToolsTests` were not run.
- `pthread_mutex_unlock`'s own instructions were not read.
- **No tier ran.** The tier tool names the Swift tier for the two files
  under `models/`; `just model-check` ran alone, by the main session's
  standing decision for a change under `models/` only.
- The weak walk was timed with the methods still roots, so no method was
  found dead in it.

## Verified by the main session

- The tree clean at 5b4841f, two commits, no process left, the scratch
  trees and builds removed, the results kept.
- `rule.txt` timed 21:34:41; the first number's file starts at 21:42:36.
  No build log is later than the first measurement's start.
- Position 3's table, the final mark's line, the hash's line, the
  replacement counts and the model's twelve tests, each read in its file.
- The model's change is seven lines: with the switch off a retirement
  asks no worker for an epoch. The default configurations reach the
  states they reached before (17 597, 508 116, 109 012).
- Findings 1, 2, 3 and position 7's caller, each read in the source.

## What it changes in the brief

The main session revised the brief's protocol with the four findings,
each marked "(part 1)": a code epoch of its own; one trampoline that is
never retired; four readers of the one table, its address in the
worker's state; three places that run with no frame of their unit. Part
2 (units and publication) goes to a build agent next; part 3 (unbinding,
the code epoch, retirement) after it.

## Open questions

The brief's three, with part 1's numbers, and one new. None is answered;
part 2 builds the recommended option of 2, 3 and 4.

1. Does unbinding ship in this module? Recommended: yes. Without it a
   test session leaks about 155 KiB of code and keeps every replaced
   method a root, and the weak walk costs 3.4 µs a final mark. The
   agent's addition: freeing real code memory can wait for the module
   that has JIT memory; the test vehicle frees nothing. The main session
   keeps the brief's part 3 as it is (retirement, the code epoch, a trap
   in a retired unit's functions), because the epoch is the part that
   can be wrong and it can be tested now.
2. May a module bound at start and units bound later share a process?
   Recommended: not yet.
3. Who publishes? Recommended: the thread that compiled, as a
   participant for the two stores.
4. New: where does the driver's trampoline live? Recommended: in one
   unit made at start and never retired (for an ahead-of-time module,
   the module's own). The VM's Swift cannot make a call in the lowering's
   convention, so the VM cannot hold it itself.

## The owner's answers (2026-12-08)

To the four questions, put together with decision 85's three and each
with its recommendation: "accept all". Unbinding and freeing ship in
this module (part 3 as the brief has it). A module bound at start and
units bound later do not share a process yet. The thread that compiled
publishes, as a participant. The driver's trampoline lives in one unit
made at start and never retired. Part 2 was started before the answer
and built the recommended option of the last three, so nothing it built
goes against an answer. Recorded with part 2's record (decision 87).
