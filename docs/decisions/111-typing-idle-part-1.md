# Typing on an idle Mac under the hot JIT, part 1: the cost was the row, not the JIT

2026-12-13. Brief, "As built", "The main session's check" and "The
default's rule after part 1": `docs/modules/typing-idle.md`. Built and
measured by a build agent from 549e566 (code 361bdee and 8eff251).
Verified by the main session with a reader and launches of its own while
the owner was away. Work files: `~/kajo-scratch/typing-idle/`.

Decision 109 left one clause that was a cost: typing on an otherwise idle
Mac missed more frames under the hot JIT, cause not known. This part
records every key and finds the cause.

## What is not met, said first

- **The rule written first did not find the cause.** By the agent's rule
  (written 06:00:25, before its first launch) the millisecond is "not
  reproduced" and every candidate is "ruled out", because the arm it
  took as the control differed from its twin by the cause itself. The
  cause below is the reading of an addendum written after the numbers
  (06:22:58). The main session's own rule had named the same control.
- **The turn to efficiency cores is inferred, not recorded.** It comes
  0.1 to 0.2 s after the time at which the type checker's check answers
  in the arms that wait for it; no record names the check's end in an
  arm that does not wait.
- **The typing is a timer's, not a person's.** A key every 51.3 ms from
  the image. Whether a person's key presses leave the main thread on a
  performance core is not known, and the main thread's QoS is not
  printed.
- **Typing in an idle Kajo app is on efficiency cores in either
  engine.** There a key takes about 3 ms to colour and 4 keys in 10 hold
  the main thread past a display-link frame. That is the product's
  number, not the JIT's. What a person sees of it is not measured: the
  count is of display-link callbacks that came late, in an app that
  draws only when something changed.
- **The bar "records on reads as records off" is not met by its
  letter.** Three of seven fields have a median outside the other arm's
  range, by 0.01 to 0.14 ms and in both directions. The same test fails
  between the start's shell and step 0a's, which differ in nothing a key
  touches.
- **Not in a key's record:** the compile thread's batches and its count
  of methods lowered (both need a core file).
- **Small corrections to the hand-back.** "All twelve" interpreted
  launches turn at key 117 or 118 is eleven by its own file.
- Not run: the 50 ms interval. Not explained: why a key on an efficiency
  core runs more instructions (4.2 against 2.5 million, interpreted).

## What was found

Five arms, twelve launches each, the order rotated, 200 keys a launch,
all at "nominal".

| arm | colouring a key, median ms | keys on efficiency cores | keys a launch that miss a frame |
|---|---|---|---|
| interpreted | 0.93 | 38 % | 36 |
| hot JIT | 2.17 | 57 % | 53 |
| hot JIT, entry at a send off | 1.94 | 49 % | 48 |
| hot JIT, typing after the type checker's check | 2.84 | 95 % | 77 |
| interpreted, typing after the check | 2.74 | 95 % | 75 |

1. Colouring a key takes about 0.5 ms on a performance core and about
   3 ms on an efficiency core, in every arm (P keys 0.52, 0.58, 0.58 ms;
   E keys 3.09, 3.04, 3.02). Most of the time on an efficiency core is
   AppKit's handling of the key before any turn of the VM.
2. The main thread moves to efficiency cores when the type checker's
   whole-image check, which the tools start on a background worker at
   the first class selection, ends: at key 117 or 118 interpreted, 76 to
   79 under the hot JIT.
3. The hot JIT ends that check two seconds sooner (4.6 against 6.6 s
   into the window). So 38 more keys of 200 are typed after it, on
   efficiency cores, and the median moves.
4. With the check finished before the typing the two engines type alike:
   2.84 against 2.74 ms, 77 against 75 frames.
5. Inside one core kind the JIT costs a key 0.0 to 0.1 ms. Four of the
   brief's five candidates explain at most 0.02 ms each there (lookups
   after a flush, sends that miss by design, the safepoint mutex, a
   compile's process-wide effect). The fifth, the clock, is the finding
   in another form: the mix of core kinds.

So decision 109's "one clause that is a cost" was not a cost of the
JIT. The row compared the engines at different phases of the same work.

## What was built

- The measuring modes (`mode=devsession`, `mode=scenario`) hold an
  activity against App Nap. AGENTS.md said they did; only `kajo-frames=`
  did. The interpreted typing row reads the same with it (the shell is
  the front app in these launches).
- A record for each key and a line for each frame gap over 1.5
  intervals, written after the window as `keys-<tag>-<run>.txt`:
  the key's times, the main thread's CPU, cycles and instructions on
  each core kind, worker 0's counter changes, the frames missed before
  the next key. `keyrecords=0` turns it off. The row gains three fields
  after its last.
- `ShellVM.mainWorkerSample()`: worker 0's counters read with no stop,
  on the thread that runs worker 0 only.
- `typewait=diagnostics`: the typing starts when the type checker's
  first check has answered.
- Four tests. No file under a core directory changed.

## The main session's check

The rule and the readings are in the module's doc under "The main session's check". In short: `check-tier done swift failed=0 5101s` on 8eff251, eight gates with `leftover=0`, no THIN or PAST row, no core file in the diff. A reader of the main session's own gives the agent's medians from the key files (0.925, 2.172, 1.942, 2.836 and 2.737 ms), with each arm's first six launches within 0.14 ms of its last six. Six launches of its own of the kept shell fall in the agent's ranges (interpreted 0.88 to 1.37 ms, hot 2.11 to 2.27) and turn to efficiency cores at the same keys (117 to 119, 77 to 78). Every writer of the counters the new sample reads was read: each runs on worker 0's own thread.

## Decided

By the main session; the owner may reverse each.

- **No fix is built in the VM**, because nothing in the VM is the cause.
  The order's "the fix as a part of its own" is dropped.
- **The default's rule is amended before its run** (the module's doc,
  "The default's rule after part 1"): typing rows type after the type
  checker's check in both arms; the rows without the wait are printed by
  core kind and decide nothing. The amendment was written after part 1's
  numbers, which hold the comparison it will read, and says so.
- **Next: a build agent runs that rule** and turns the developer UI's
  default on if it reads yes (the owner, decision 105: "yes it should").
  Then part B, then inlining.
- **The key records stay on** in typing launches.
- **Keeping the main thread on performance cores while a person types
  is not built now.** It has no VM or AppKit switch, and it costs
  energy; it is measured first if it is wanted.
- Still step 0 items of the next core module: a token for the host's
  own save, a progress word for the long byte primitives.

## Not verified

- The four new tests were not read line by line; no gate was run again.
- Step 0a's rows and the records' cost rows were read from the agent's
  range files only.
- A person's typing, the main thread's QoS, the 50 ms interval.

## For the owner

Nothing blocks. One question: is typing on efficiency cores in an idle
Kajo app (about 3 ms a key in either engine) worth a module of its own?
Recommended: not now; first see whether a person's typing shows it.
