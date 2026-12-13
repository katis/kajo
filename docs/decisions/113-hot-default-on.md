# 113. The developer UI's default on the Mac is the hot JIT (the rule's fourth reading)

2026-12-13. Run and built by a build agent from b6781f5 (commits bcac334,
9aace07 the final code commit, a820b8c), verified by the main session
with a reader and launches of its own while the owner was away. The
module's doc is `docs/modules/typing-idle.md` ("The default's rule,
fourth reading", "The main session's check of the fourth reading").
Before it: decisions 108, 109 and 112 (the rule read no three times, the
third time on a row that could not run).

The Kajo app and the Mac shell's `mode=dev` now run the hot JIT when no
`jit=` is given. `jit=off` names the interpreter. A default that cannot
compile runs interpreted with one line that says why.

## What is not met, said first

- **The rule was changed after a run.** Run 3 read NO on one row that
  could not run in either engine. The addendum that replaced that row
  (typing beside the storm without the wait for the type checker,
  guarded by each key's core kind) was written after run 3's numbers,
  before the new block's first launch (10:38:18 against 10:42:10). The
  YES is the fourth reading, one block of 36 launches, run once.
- **Every reading of the new row is YES above the twins.** The hot JIT
  is measurably a little worse beside the storm, under every bound:
  colouring a key 0.806 ms against 0.793 (d 0.013; the two interpreted
  arms differ by 0.003; bound 0.2), the draw 4.455 against 4.435, and
  frames missed outside typing 19 against 17 a launch of about 1400 (d
  2.0; twins 0.5; bound 10).
- **The two p99 readings could not have read NO.** Six launches of 36
  (three interpreted, three hot) have a colouring p99 of 45 to 104 ms
  where the other thirty read 4.2 to 5.2, so the interpreted range, and
  the bound, is 52 ms. What those keys are is not read.
- **Memory is not a clause, and it differs.** Beside the storm the hot
  arm's footprint is 905 MB (849 to 962) against 812 and 797 for the
  interpreted arms (763 to 863), with 0.52 MB of code. Cause not
  established (a faster storm allocates more, or the JIT's own memory).
- Positions 25 to 36 ran at thermal state "fair", all arms alike.
- The typing is a timer's, not a person's.
- **The default is on for macOS only.** `DevMode.hotByDefault` is false
  on iOS, which carries no compiler (the agent's reading of "the default
  for development on the Mac").
- The gates' launch of the default asks for the word `jit-hot` in the
  host's line and the image's, not for a method compiled (the launch
  quits at once: `jit_lowered=0`). Code compiled and entered is asked by
  the tests mode under `jit=hot`, as before.
- The Swift tier ran on the final code commit, 9aace07; the doc commit
  a820b8c follows it. `mac-shell-tests`, whose command changed, is in no
  tier of this diff and was run by hand on 9aace07 (rc 0, 110 s).
- The block ran through a copy of the driver (`devblock4.sh`) that stops
  when the warm-up fails; the warm-up did not fail.
- **A session token was in kept files.** Twenty-two `env.txt` files
  under `~/kajo-scratch/` (gate runs since AOT 1's follow-ups) held the
  value of the desktop app's session token, because the main session's
  prompts said "save `env`". None is in the repository. The main session
  replaced each value with `<redacted>`, and prompts now ask for `PATH`
  and the tools' versions only (`docs/PROCESS.md`).

## What the block read

Row Ts: `mode=devsession classes=2000 typing=200 rate=20
typing-interval-us=51300 load=storm`, arms O1 and O2 (`jit=off`) and H
(`jit=hot`), twelve rounds, the order rotated each round, a warm-up
first. No launch failed, every H launch said `engine=jit-hot` with no
fallback and every O launch `engine=interpreter`. The guard: 0 keys of
2400 on an efficiency core in each arm. One group (windows 11.52 to
11.68 s).

| reading | O1 | O2 | H | off | d | twin | range | bound | |
|---|---|---|---|---|---|---|---|---|---|
| colouring p50 (ms) | 0.795 | 0.792 | 0.806 | 0.793 | 0.013 | 0.003 | 0.038 | 0.200 | YES |
| colouring p99 | 4.957 | 4.946 | 5.045 | 4.957 | 0.088 | 0.011 | 52.468 | 52.468 | YES |
| draw p50 | 4.435 | 4.436 | 4.456 | 4.435 | 0.021 | 0.001 | 0.185 | 0.200 | YES |
| draw p99 | 8.512 | 8.491 | 8.533 | 8.499 | 0.034 | 0.021 | 51.353 | 51.353 | YES |
| missed outside typing | 16.5 | 17 | 19 | 17 | 2.0 | 0.5 | 10 | 10 | YES |

Run 3's fourteen other readings stand (twelve YES, two NOT DECIDED: the
long groups of the scripted session beside the storm). Verdict: YES.

## Built

- `DevMode.hotByDefault` (`Sources/KajoShellCore/DevModes.swift`) is
  true under `#if os(macOS)` and false elsewhere. The measuring modes and
  the demo pass `hotByDefault: false` as before.
- `ShellEngineTests.theDeveloperUIsDefaultOnTheMacIsTheHotJit` (failed
  with three issues before the flip, passes after).
- The gates `apps` and `mac-shell-tests` launch `mode=dev quit=1` (must
  say `jit-hot` twice, no `fallback=`) and `mode=dev jit=off quit=1`
  (must say the interpreter); `gl_check_mactests` asks for both lines
  and fails on any fallback. `check-tier-test` has 265 checks.
- The Swift tier `failed=0` in 5052 s on 9aace07, every gate
  `leftover=0`, no THIN and no PAST margin; the compiler shard has 244
  tests.

## The check in short

Under `~/kajo-scratch/typing-idle/default/verify/rule-4.txt`, written
10:40:25, before the block.

- The rule's and the addendum's hashes are unchanged.
- The main session's own reader (`verify/rd4.py`) over the block's raw
  rows and key files gives the same verdict and the same medians; two
  numbers differ in the third digit (the draw p50's O2 4.432 against
  4.436 and its range 0.163 against 0.185), both YES.
- The diff: one constant, one test, three scripts, two comments. No core
  file.
- The tier read from its files.
- The shell linked at 12:21:15 on 9aace07, launched by the main session
  (`verify/w6/`): `mode=dev quit=1` says `session_engine=jit-hot
  engine=jit-hot`; with `jit=off` the interpreter twice; with
  `KAJO_COMPILE_REFUSE=1` `engine=interpreter fallback=refused` and the
  line "engine: the default engine is the hot JIT, and its first unit
  was not made: ...", exit status 0.
- The agent's doc is one hunk at the file's end, no line removed; no
  process left; the tree clean.

## Decided

By the main session, and the owner may reverse each.

1. The default is on, as the rule said it would be if it read YES
   (the typing-idle brief's third choice: "the default turns on without
   asking again if that rule reads yes").
2. iOS stays false: the shell there carries no compiler, and a default
   that always falls back is a line of noise at every launch.
3. A gate run's `env.txt` holds `PATH` and the tools' versions, never
   the whole environment.
4. Next is part B (a generated app's Debug build carries the compiler),
   then inlining.

## Not verified

- The Kajo app launched with no `mode=` (the product) by the main
  session: the agent's launch says `session_engine=jit-hot` and the
  launch report `engine=jit-hot`; the main session launched `mode=dev`
  only. No file under the real `Application Support/Kajo` is newer than
  today.
- Why the hot arm's footprint is 100 MB larger beside the storm.
- What the six launches' 45 to 104 ms keys are.
- A person typing; a session of hours under the default.
- The agent's reader line by line (its numbers were compared).

## For the owner

Nothing blocks. One thing to know: `jit=off` on the Kajo app's command
line is the way back to the interpreter if the default misbehaves.
