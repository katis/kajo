# The main loop's place, and the hot JIT as the default of `kajo test`

2026-12-11 and 12. Built by a build agent from 20e6b05 under the brief
`docs/modules/loop-pin-hot-default.md`. Verified by the main session
from the files and with runs of its own under a rule written when the
agent was started (`verify/rule.txt`, 2026-12-11 18:05; its addendum
2026-12-12 00:07, before any row of the main session's), while the owner
was away. What was built, with every table, is "As built" in the
module's doc; this record says what it comes to, what the main session
checked and what it decided. The owner's answer of 2026-12-11 about the
Mac apps is recorded with it.

The module did three things. It made two thin tests of the last tier
wait on what they wait for. It measured what the product's own build
pays for where the main loop lies, and tried two ways to pin the place.
And it made the hot JIT the default engine of `kajo test` on the Mac,
with every run saying which engine ran it.

## What is not met, said first

- **Nothing pins the main loop's place.** The brief asked for a pin
  with a gate that fails when the loop moves. Under the agent's rule,
  written before its first row, both pins tried cost the product's own
  build more than its spread (0.6 percent) on `arith` (1.2 and 2.6
  percent) and `floats` (1.1 and 1.2 percent), so nothing is pinned and
  the gate is printed lines that fail nothing: `just arc-check`,
  `scripts/ab.sh` and `just new-check` print where `interpret` starts.
  The same pins made `alloc` and `closures` 1.6 to 2.9 percent faster;
  over the twelve kernels they read 0.997 and 0.996 by the geometric mean (the
  main session's arithmetic on the agent's table).
  A pin is a trade between rows, not a gain.
- **Decision 105's explanation is narrower than it was written.** It
  said the loop at 32 mod 64 costs `sends` 3 percent against 0 mod 64.
  That was true of the two builds it compared and is not a rule: this
  module's own tier A/B has the base's loop at 0 and the head's at 32
  mod 64 and reads `sends` and `st-sends` 1.000, and two more builds
  at 0 and 32 (the A/B's flags with no `-enable-testing`) read `sends`
  0.999. What stands of decision 105: the code did not change, the same
  code at another address ran slower, and moving it back made it fast
  again. What does not stand: that the offset in a 64-byte line says
  which address is fast. No counter below cycles was read, so what in
  the CPU prefers one layout is still not shown.
- **The agent's "five places" of the loop were two.** Its four padded
  builds each move the code behind `Headless.o` by 4 mod 16 (52, 68, 84
  and 100 bytes) and put the loop at 0 mod 16, where the start has it
  at 12. On five rows the four agree with each other within 0.2 percent
  and differ from the start, and both pins (the loop at 0 mod 64) read
  the same way. The main session built one more place, the start's
  phase at another offset (28 mod 64): `arith` and `floats` then read
  as the start (1.002 and 1.001, where the builds at 0 mod 16 read
  1.011 to 1.015), and `alloc` and `sends` do not (0.980 and 0.991, as
  the other padded builds). So two rows follow the code's phase in a
  16-byte step and two follow something else. By the addendum's rule
  the reading "the rows follow the phase" is not decided.
- **The module itself moved the product's interpreted speed.** Step 3
  added code to the command-line tool, whose objects link before the
  VM's, and the product's loop moved 7164 bytes (12 to 8 mod 64) with
  no VM file changed. The head's own `kajo` against the start's, the
  main session's run, at equal instructions: `sends` 0.982, `alloc`
  0.980, `arith` 1.013, `floats` 1.012. Two rows up and two down by 1
  to 2 percent, and no gate reads it: the A/B's builds are another
  form and their rows read 0.999 to 1.006.
- **Product code changed for a test's wait.** Step 0b added a public
  method to `ProtocolClient` in `Sources/KajoDev/Client.swift`
  (`send(_:_:quiet:ceiling:)`), used by one test. The brief said tests
  only. The method is what the wait needs and is kept; it is said here
  because a Debug app links that file.
- **One margin is THIN and has grown five tiers in a row.**
  `protocol.method.compile.aLongChainOverTheProtocolIsAReply` read 714,
  870, 889, 875 and now 1016 of 1200 s under the loaded sanitizer
  (parts 2b, 2c, 3a, 3b and this tier). It is not this module's test.
  Why it grew by 141 s here is not established; the eight new engine
  tests each start a `kajo` beside it, which is a guess.
- **The round trip still has one long quiet stretch**, 117 of 300 s
  under the loaded sanitizer: one class's line, Object's, from
  `Smalltalk methodListsOf:`, which appends a line per method to one
  growing String. The old clock read 251, 262 and 290 of 300 s; the
  new wait is on the target's lines and is no longer thin, and the
  kernel's method was not changed.
- **The tier tool chose the Swift tier for this diff** (no file under a
  core directory changed, the pin not being built). The agent ran the
  core tier because its prompt asked for it; `failed=0` in 9884 s on
  c72a455.
- **Step 3's speed rows are of e403ecd**, two commits before the final
  code commit; the two commits change a message string in the client
  and a test file.
- **The Smalltalk tier now needs the lowering's library** (cargo's
  product, through `scripts/lower-build.sh`) and is 226 s longer: the
  gate `jit-default` runs the kernel's and the development image's
  tests under the debug `kajo`'s default.
- **`scripts/ab-table.py`'s mark says more than is known.** When the
  two sides' loops lie at different offsets the table prints "the
  interpreted rows move with the place alone", in a tier whose own
  table shows two places and no difference. Not fixed here.
- Not reached by any run: the changed line of `scripts/dist.sh` (the
  bundled `kajo test` says `--jit off`), which is in the dmg path.
- No device was measured, the tier's own iPhone matrix apart. `--jit`
  was not run on Linux. A `kajo` built by Xcode's toolchain was not
  run.
- The agent left a `tail -F` of its tier's log running after its
  hand-back; the main session ended it by pid. No Kajo process was
  alive.

## What the placement rows say

The agent's rule (`rule/step1-rule.txt`, 2026-12-11 18:14:31, the first
row 18:33:12): eight builds of 20e6b05 in the product's form (`swift
build -c release --product kajo`), the twelve kernels at 1 worker, five
runs with the arms' order rotated, 480 launches, every launch printed.
The spread, the start built twice, is 0.6 percent in median cycles.
Instructions are equal to 0.03 percent on every row and arm and the hot
path's 133 functions are the same in every padded arm, so every
difference below is where the code lies.

Median cycles over the unpadded build (P, the loop at 12 mod 64), from
`step1/read1.txt` and `step2/read1.txt`:

| kernel | loop at 0 | 16 | 32 | 48 | every function aligned to 64 (C1) | the loop in its own section (C2) |
|---|--:|--:|--:|--:|--:|--:|
| alloc | 0.988 | 0.976 | 0.980 | 0.980 | 0.973 | 0.971 |
| arith | 1.013 | 1.013 | 1.015 | 1.013 | 1.012 | 1.026 |
| closures | 0.983 | 0.983 | 0.983 | 0.977 | 0.984 | 0.978 |
| fib | 1.000 | 0.978 | 0.996 | 0.987 | 0.989 | 0.990 |
| floats | 1.009 | 1.012 | 1.011 | 1.012 | 1.011 | 1.012 |
| ivars | 1.006 | 1.006 | 1.006 | 1.006 | 1.007 | 1.009 |
| sends | 1.000 | 0.989 | 0.986 | 0.981 | 0.995 | 0.985 |
| storeheavy | 1.010 | 1.008 | 1.009 | 1.009 | 1.007 | 1.007 |
| walk | 0.993 | 0.995 | 0.999 | 0.995 | 0.996 | 0.991 |
| st-closures | 0.999 | 0.998 | 0.999 | 0.986 | 0.994 | 0.990 |
| st-ivars | 1.007 | 1.007 | 1.009 | 1.008 | 1.009 | 1.006 |
| st-sends | 0.997 | 0.995 | 0.997 | 0.991 | 0.992 | 0.990 |

Read by the main session, every column:

- Six ways of laying the code out differently from the start's all read
  alike against the start: `arith`, `floats`, `ivars`, `storeheavy` and
  `st-ivars` 0.6 to 2.6 percent slower, `alloc` and `closures` 1.2 to
  2.9 percent faster. The start's own layout is the odd one. On those
  rows the loop's offset in a 64-byte line (0, 16, 32, 48) changes
  nothing.
- The offset in a line shows on three rows only: `sends` (1.000 at 0,
  0.981 at 48, and the fastest launch at 0 reads 0.989), `fib` (0.978
  at 16) and `st-closures` (0.986 at 48).
- By the agent's rule the product's build is "sensitive" and the place
  to pin would be 48 mod 64. No mechanism that holds 48 was found (a
  section of its own lands on a 64-byte boundary; 48 needs an order
  file in every link), so the two candidates put the loop at 0.

The main session's own run (`verify/rows/run1.txt`, `rows/read1.txt`;
the addendum of 00:07:10, the first row 00:12:39): five builds in the
product's form, five kernels at 1 worker, five runs with the arms'
order rotated, 125 launches, checksums and sends equal on every launch,
instructions within 0.02 percent of P's; load 4.8 at the start (the
builds had just ended) and 2.4 at the end. P, P16 and P48 are the
agent's arms built again (its patches); P28 is the main session's pad
(`verify/patches/P28.diff`), the start's phase mod 16 at another offset
in the line; H is the head c72a455 as it is. Median cycles over P:

| kernel | P16 (16 mod 64) | P28 (28 mod 64) | P48 (48 mod 64) | H (8 mod 64) |
|---|--:|--:|--:|--:|
| sends | 0.989 | 0.991 | 0.982 | 0.982 |
| st-sends | 0.997 | 0.999 | 0.992 | 0.993 |
| arith | 1.014 | 1.002 | 1.015 | 1.013 |
| alloc | 0.976 | 0.980 | 0.977 | 0.980 |
| floats | 1.011 | 1.001 | 1.011 | 1.012 |

- The agent's rows repeat: P48 over P reads `sends` 0.982 and
  `st-sends` 0.992 where its table has 0.981 and 0.991, and P16 reads
  0.989, 0.997, 1.014, 0.976 and 1.011 where it has 0.989, 0.995,
  1.013, 0.976 and 1.012. By R3 the two runs agree.
- The phase reading (the addendum's M16) is not decided by its rule:
  P28 lies within the spread of P on `arith` and `floats` and past it
  on `alloc`, in P16's direction. Row by row: `arith` and `floats`
  read fast in the three builds whose code lies at 12 mod 16 (P, the
  agent's second build of P, P28) and 0.9 to 2.6 percent slower in the
  seven that lie at 0 or 8 mod 16 (the four pads, the two pins, the
  head); `alloc` reads 1.2 to 2.9 percent faster in every build but
  the start's two, whatever the phase, and `sends` 0.5 to 1.9 percent
  faster in all but one (the loop at 0 mod 64: 1.000 by the median,
  0.989 by its fastest launch).
- Nothing is built from this. It says where a next look would start:
  two rows follow a 16-byte phase of the code behind `Headless.o`, and
  no arm yet tells the loop's own phase from another function's.

## What was built

- **Step 0a.** The tools tag test asks for its class removal again
  each time the refusal says a Process holds the class, inside the wait
  it already had, and prints how often it asked and each refusal's
  text. Forced with a Process that holds the class for 5 s: 3 of 3
  failed on the start, 0 of 3 after (157 to 160 asks).
- **Step 0b.** The round trip's two digests are made class by class and
  the target writes a Transcript line as it goes; the client waits
  until 60 s pass with no line (300 s under the sanitizer) or 600 s in
  all (3600 s). Forced with a 15 s delay a class: 3 of 3 failed on the
  start's clock, 3 of 3 pass after.
- **Steps 1 and 2.** The measurement above. `just arc-check` also
  builds the product's form and prints `loop: <binary> interpret=0x...
  mod64=<n>` for both builds (48 s more); `KAJO_ARC_LOOP_MOD=<n>` makes
  any other offset fail it by hand (exit 3). `scripts/ab.sh` prints
  both sides' places and its table marks a difference. `just
  new-check` prints each product's place. Eight product binaries have
  the loop at seven different offsets.
- **Step 3.** `kajo test` with none of `--jit`, `--compile`, `--native`
  and `--bind-late` runs as `--jit hot` on macOS when the image is a
  development image and the lowering is found. When it cannot compile
  it runs interpreted, says why in one line, and its summary says
  `engine=interpreter fallback=<word>`; it never fails a run for that.
  A release image and Linux run interpreted with no line. `--jit off`
  names the interpreter. Every `kajo test` summary and every `kajo run`
  line says `engine=`. `kajo run` stays interpreted by default. An
  explicit `--jit hot` with no lowering still exits 1.
- **The gates.** `kernel-test` and `tools-test` say `--jit off`, which
  is what they ran before. The new gate `jit-default` runs the default
  and fails unless both summaries say `engine=jit-hot`; it is in the
  Smalltalk, Swift and core tiers and the weekly run. `native-jit`
  joins the core tier (137 s), under a rule written before it was
  timed. The Linux gate's `kernel-test` piece asserts
  `engine=interpreter`.
- **What the default buys** (the agent's rows on e403ecd, three
  launches an arm, medians, the default over `--jit off`): the kernel's
  268 tests 0.770 in wall clock and 0.946 in CPU in a release build,
  the development image's 366 tests 0.872 and 0.914; in a debug build
  0.728 and 0.738, and 0.721 and 0.720.

## What the main session checked

Under `verify/rule.txt`, ten clauses.

- **R1, the tier** (`check/gates.log`): 24 gates on c72a455, each `rc=0
  leftover=0`, `check-tier core failed=0 9884s`. The list is the dry
  run's for a core change plus `check-tier-test`.
- **R2, the dispatch loop.** No file under `Sources/KajoVM` changed
  (`git diff --stat 20e6b05..336c9f4`). The agent's disassembly diff
  is of 21:17, after the final code commit of 21:08: 411 functions
  compared, 411 the same, `interpret` among them.
- **R3, step 1 on the raw launches**: above.
- **R4, the pin**: nothing is pinned and the record says so first. The
  printed line exists in the tier's `arc-check.txt` (the testing build
  at 56 mod 64, the product's at 8) and failed nothing.
- **R5, the default, by running the head's release `kajo`.**

  On the kernel image that `kajo` built (`verify/r5/`, 271 tests; the
  binary is of 21a5c94, and the commit after it changes a test file):
  with no engine named, `engine=jit-hot`, 271 passed, a native event
  with `"jit":"hot"`, 10.1 s where `--jit off` took 11.4 s; `--jit
  off`: `engine=interpreter`, 271 passed, no native event;
  `KAJO_LOWER_LIB` naming no file: 271 passed, `engine=interpreter
  fallback=no-lowering` and one line ("the default engine is the hot
  JIT, and no lowering was found (KAJO_LOWER_LIB names ..., which does
  not exist); the tests run interpreted (--jit off names the
  interpreter)"); `KAJO_COMPILE_REFUSE=1`: 271 passed,
  `fallback=refused` and one line; an explicit `--jit hot` with no
  library: exit 1 with its own line; `--jit off --compile all`: exit
  2; `kajo run` of `sends` and `fib` with no engine named:
  `engine=interpreter`, checksums 1066666666666668 and 24682992, the
  fixture's. A release image runs with `engine=interpreter` and no
  line, and 265 of its 271 tests pass with 6 errored (exit 1); the
  start's `kajo` reads the same 265 and 6 on the same image, so the
  rule's "a release image passes" was the main session's wrong
  expectation and not the module's doing.
- **R6, the scripts.** Every `kajo test` in a gate names its engine but
  three, each on purpose: `jit-default` (the default itself, asserted
  as `engine=jit-hot`), the Linux `kernel-test` piece (asserted as
  `engine=interpreter`) and `scripts/linux.sh`'s `--list`, which runs
  nothing. The `just kernel-test` recipe names none, so by hand it now
  runs the hot JIT; the gate passes `--jit off`. `just golden` runs
  `kajo run`, which stays interpreted, and does not assert the engine.
  The tiers' lists in `scripts/check-tier.sh` are the ones the
  Verification paragraph now gives.

  `scripts/check-tier-test.sh` by the main session: rc 0, 247 checks
  (`verify/r6-check-tier-test.txt`).
- **R7, step 0.** Test code only, but for the client's new method
  (above). The forced runs' files hold the counts the hand-back gives
  (0a: 3 failed before at `asks=1`, 3 passed after at 157, 160 and 160
  asks; 0b: 3 failed before with "no reply to evaluate within 60.0 s",
  3 passed after with a longest quiet stretch of 15.6 to 15.7 s). In
  the tier's loaded sanitizer gate the tag test's removal wait read 2.0
  of 60 s and the round trip's 117 of 300 s quiet and 227 of 3600 s in
  all.
- **R8, the module's suites by the main session.**

  `swift test --filter` over `TestEngineTests`, the tag test and the
  round trip in a plain debug build (`verify/r8-suites.txt`): rc 0, 10
  tests in 3 suites passed in 9.3 s; the tag test asked once
  (`asks=1 refusals=0`), the round trip's two waits took 1.0 and 0.3 s
  with a longest quiet stretch of 0.5 s.
- **R9, the doc**: the text above "As built" is 20e6b05's.
- **R10, the numbers**: the tables of steps 1 and 2 are the raw files'
  to the digit; the tier's A/B, margins, test counts and matrices are
  as the hand-back says; `new-check` reads `lowering=0` for five app
  binaries. The by-hand gates of 20:25 to 20:58 are older than the
  final code commit and were all run again by the tier.

## The owner's answer (2026-12-11): the Mac apps

Asked with the module's brief: should the Mac apps (the Kajo app and a
generated app's Debug build) carry the compiler and run the hot JIT
too? The owner: "they should".

Read by the main session, which the owner may correct: yes; the order
is the recommended one, after serving under the JIT works from the
command line; a Release app never carries the compiler; the Kajo app's
signature gains the allow-jit entitlement that `kajo` has, and the
Developer ID signature and notarization stay the owner's. Nothing of
it is built. Known cost: about 3.8 MB more in a binary (`kajo`'s own
size with and without the lowering).

## Decided

By the main session, and the owner may reverse each:

- Recorded with nothing pinned. The loop's place stays printed, and an
  A/B whose two sides differ at equal instructions is read with a
  control: the base built twice, or the base with a dead function.
- The agent's question 1 (pin the A/B's own builds with the loop in a
  section of its own, behind a flag only `scripts/ab.sh` passes): not
  now. The evidence here is that the loop's own offset does not carry
  most of the cost, so pinning one function may not hold an A/B still.
  It is an idea row of the plan whose first step is that measurement:
  the A/B's form with and without the section, under three planted
  layouts.
- The agent's question 2 (an order file to reach 48 mod 64): no. The
  best place moves with the next change.
- `native-jit` in the core tier and `jit-default` in three tiers and
  the weekly run: as built.
- The brief's five choices stand as built: `kajo run` without
  `--protocol` stays interpreted; a default that cannot compile runs
  interpreted with a line; the pin was to be chosen by a rule and none
  passed; the gates name their engines and the default has a gate in
  every tier that runs the kernel's tests; no device was measured.
- Next is serving under the JIT (`kajo run --protocol`), then the Mac
  apps, then inlining (ADR 0016). The serving module's step 0: the
  long-chain protocol test waits on the target's progress and not on
  a 1200 s clock; `Smalltalk methodListsOf:` writes to a stream;
  `scripts/ab-table.py`'s mark says what is known.

## Not verified

- What in the CPU prefers one layout to another.
- Why the long-chain margin grew by 141 s in this tier.
- Which request's Process held the class in part 3b's failing tag test
  (the agent's reading names `DevSession>>classHierarchy`'s block; no
  gate of this tier was refused).
- `kajo test`'s default on a `kajo` built by Xcode's toolchain, in an
  app, on a long session, or with more than the kernel's and the
  development image's tests.
- The Developer ID signature and a dmg: `scripts/dist.sh`'s changed
  line ran in no gate.

## Files

`~/kajo-scratch/loop-pin-hot-default/`: the facts and the prompts
(`facts.md`, `prompt.md`), the agent's rules with their times (`rule/`),
step 0's forced runs (`step0/`), step 1's and step 2's raw launches and
tables (`step1/`, `step2/`), the patches never committed (`patches/`:
the four pads, `A32.diff`, `C1.diff`, `C2.diff`), the section probes
(`probes/section/`), step 3's rows (`step3/rows.txt`), the gates by hand
(`gates/`), the disassembly diff on the final code commit
(`runs/disasm-final/`), the start against itself (`ab-control/`), the
tier's output (`check/`), the Verification text as the agent wrote it
(`agents-verification.md`), the scripts (`scripts/`), the main session's
check (`verify/`: `rule.txt` with `rule-time.txt` and
`rule-addendum-time.txt`, `answer-note.txt` the owner's answer as
noted, `scripts/` (`build-all.sh` builds the five arms again; the
builds themselves were removed), `build/addresses.txt`,
`patches/P28.diff`,
`rows/run1.txt` with `rows/read1.txt`, `r5/`, `r6-check-tier-test.txt`,
`r8-suites.txt` and each one's result line) and the record
(`record/106.md`, `lessons.txt`, `record106.py`).
