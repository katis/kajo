# 112. The developer UI's default, the rule's third run: NO by the letter, on a row that cannot run

2026-12-13. Run by a build agent from 644ada3 under the main session's
rule (`~/kajo-scratch/typing-idle/default/rule.txt`, written 08:00:00,
first launch 08:05:30), verified by the main session with a reader of its
own while the owner was away. No code changed; the agent's two commits
(899dbf0, 90aea5e) are the module doc's section "The default's rule,
third run". No tier is owed.

## What is not met, said first

- **The rule reads NO and the Kajo app still does not run the hot JIT by
  default.** No clause read NO. Twelve readings are YES and seven are NOT
  DECIDED. The NO is one block that is undecided as a whole: typing after
  the type checker's check, beside the storm. All 36 of its launches, and
  its warm-up, ended at the bench's 150 s wait for the checker's first
  answer, twelve in each arm, before any key was typed.
- **The row could not run, and the rule's author never tried it.** The
  main session wrote the row into the rule (decision 111's amendment: a
  typing row types after the check) and no launch of it beside the storm
  was made before the rule's time was stamped. Read in the code, not
  forced: the checker's Process runs at the user background priority
  (`TypeService`), the storm's Processes take every worker (754 s of CPU
  in a 150 s window on five workers), so the check does not finish. In
  either engine.
- **The block cost 93 minutes of the run's 148** and told nothing. The
  agent's driver went on after the warm-up had failed the same way.
- **The NO measured no cost.** No d is above its bound. The one real
  difference in the table is the JIT's set-up before the first frame, 8.6
  ms in `mode=dev` and 9.4 ms in the Kajo app on every hot launch, under
  the floor of 20 ms (decision 109's number again).
- **The scripted session beside the storm is read in one group only.**
  The interpreted launches fall in two modes again (4.2 to 4.7 s and 10
  to 12.7 s, one at 19.6 s): 11 of 24 interpreted launches are in the
  long modes and 2 of 12 hot ones. The rule reads the short group (YES, d
  3.5 frames against a bound of 16) and leaves the others NOT DECIDED.
  Why the session has two lengths is still not known.
- **Every eighth launch of the Kajo app was late again** (positions 3,
  11, 19, 27 and 35; one hot, two and two interpreted), left out as the
  rule says.
- **The typing rows idle ran at thermal state "fair"**, every launch of
  every arm.
- **Step 3 was not done** (the default, its tests, the gates' launches,
  the tier): the verdict was NO.

## What the run found

| clause | interpreted | hot | d | bound | reading |
|---|---|---|---|---|---|
| scripted session idle, frames missed | 42 | 44 | 2.0 | 18 | YES |
| scripted session beside the storm, short group | 44 | 47.5 | 3.5 | 16 | YES, above the twins |
| the same, the two long groups | | | | | NOT DECIDED |
| typing after the check, idle: colouring a key, median (ms) | 2.581 | 2.615 | 0.034 | 0.517 | YES |
| the same, 99th percentile | 6.799 | 7.136 | 0.337 | 3.0 | YES, above the twins |
| the same: to the draw, median | 5.317 | 5.336 | 0.019 | 0.34 | YES |
| the same: to the draw, 99th percentile | 9.038 | 9.188 | 0.150 | 2.0 | YES |
| the same: frames missed outside the typing | 16 | 16.5 | 0.5 | 7 | YES |
| typing after the check, beside the storm (five readings) | | | | | NOT DECIDED, the block |
| first frame, `mode=dev` (ms) | 368.9 | 374.2 | 5.3 | 54.2 | YES |
| engine chosen to runtime made, `mode=dev` | 58.15 | 66.7 | 8.55 | 20 | YES, above the twins, 12 of 12 |
| first frame, the Kajo app | 360.2 | 365.8 | 5.6 | 59.7 | YES |
| engine chosen to runtime made, the Kajo app | 56.8 | 66.2 | 9.4 | 20 | YES, above the twins, 11 of 11 |
| idle wake-ups a second | 0.533 | 0.500 | -0.033 | 1.0 | YES |

The typing rows without the wait (no clause reads them) are part 1's
findings again: idle, the interpreted launches turn to efficiency cores
at key 117 to 119 and the hot ones at 76 to 82, with the share of keys
on efficiency cores 0.395 against 0.579. Beside the storm every key of
both arms is on a performance core: colouring 0.788 against 0.803 ms,
frames missed while typing 6 to 12 against 6 to 11.

## The check in short

The readings are in the module's doc under "The main session's check of
the third run". The rule's file is byte for byte what it was (its hash)
and older than the first launch. A reader of the main session's own
(`default/verify/rd.py`, nothing of the agent's in it) gives every
clause's medians, d, range and reading as the agent's does, and the same
verdict; one range differs (the draw's median: 0.365 against the agent's
0.337 ms, both YES at a d of 0.02). Every block's arms rotate by one a
round; every hot launch says `engine=jit-hot` with no fallback and every
other launch the interpreter; no work counter is zero. The doc's diff is
one hunk at the end; no process of the agent's was left; no kept file
holds a token.

## Decided

By the main session, and the owner may reverse each.

1. **Run 3 is NO and is recorded as NO.** Nothing of the default changed
   by it.
2. **A fourth reading, under an addendum written after the numbers**
   (`default/rule-addendum.txt`, 10:38:18; it says what its author had
   read). The row that cannot run is replaced by the same typing row
   without the wait, three arms, twelve rounds. What the wait was for,
   both arms typing in one machine state, is checked directly: if more
   than 5 percent of any arm's keys are typed on efficiency cores the
   block is not decided. Run 3's other readings stand, each read under a
   rule written before its launches. A build agent runs the one block;
   the default turns on if the reading is YES, and the owner asked for
   that default twice. This is a rule changed after a run, which the
   process allows only when it is said: it is said here and in the
   addendum.
3. **The type checker beside a busy image is not a module now.** While a
   program's Processes use every worker, type diagnostics do not arrive.
   That is the design's word ("below the user's priority") and it is
   noted for the owner.
4. **A driver stops a block whose warm-up fails as a launch would.** A
   line in the next prompt, not a script of the repository.

## Not verified

- Why the checker does not answer beside the storm (read, not forced),
  and whether it would answer after more than 150 s.
- The agent's reader line by line; the main session's own agrees with it.
- Why the scripted session beside the storm has two lengths, and why the
  hot arm is in the long one less often.
- Why the Kajo app's every eighth launch is late.

## For the owner

Nothing blocks. One thing to know: the Kajo app's default is still the
interpreter after a third run, and this time no measurement said the JIT
costs anything; one test row of the main session's rule could not run.
The fourth reading is under way. One question, not blocking: should the
type checker keep making progress while a program uses every worker
(recommended: not now; it is the price of never slowing the program)?
