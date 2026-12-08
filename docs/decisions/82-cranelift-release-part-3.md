# Release with Cranelift, part 3: the float path and three code shapes; the device rule fails on `walk` alone, and on size

Decision 81's answers 2 to 4 (the owner, 2026-12-07: "go with recommended
for all for now"): part 3 briefed after a read-only review of the
lowering, built by a build agent, verified by the main session. Built
2026-12-07 and 08 from `docs/modules/cranelift-release-part-3.md`, whose
"As built" section holds the tables. Starting commit 0237640, final code
commit c49a765. The core tier ran on 5a4749b, which differs from c49a765
in one doc file: `failed=0`, 21 gates, 10 688 s
(`~/kajo-scratch/cranelift-part-3/check/gates.log`). The rule's copy is
timed 21:25:29, half an hour before step 1's first number.

## Not met and not verified, said first

- **The device rule reads "does not stand" on both devices** for the pair
  that ships (the lowering's product configuration K over the C product
  P), on one kernel both times: `walk` slower than interpreted by more
  than the spread (iPhone 1.078 with s 0.025, iPad 1.077 with s 0.020).
  Every other clause of speed is met: the geometric mean of K over P is
  0.887 and 0.901, and no kernel is above 1.18.
  - iPhone: what ships today fails the same clause by the same margin (P
    over I 1.087). K's cycles on `walk` are P's (0.992). The native arms
    run the performance core at 2.78 to 2.94 GHz, the interpreter at 2.95
    to 3.03.
  - iPad: K's three launches of `walk` read 5044, 5835 and 5823 ms at
    equal instructions and clock; C's read 5680, 4904 and 4904. A launch
    lands in one of two modes 16 percent apart, and the median of three
    put K in the slow one. Three launches of eighteen were slow. This is
    not a rate.
- **The size clause reads "does not stand".** The lowering's product
  module is 2.087 of P's text on the kernel image (4 780 880 against
  2 291 296 bytes) and 2.086 on the Sample's image. No size lever passed
  the rule: a send helper takes the module to 1.006 of P's text for 8.5
  percent of speed by the geometric mean and 49.6 on `fib`; Cranelift's
  `speed_and_size` changes no byte.
- **The rule's cost clause was read against a wider spread than its text
  names.** The clause is "costs no other kernel more than the spread"; the
  base against itself read 0.026 and the agent took the bounds run's
  control arm, 0.036. By the text three of the four built changes would
  not have been built. The agent said so in the choice, before step 2.
  The main session's reading of the same rows: the cost on `closures` is
  real, about 3 percent in cycles in two separate runs (1.032 and 1.035,
  then 1.029 and 1.034 with the base at 0.999), under the fused comparison
  and under the split store check, with fewer instructions. `arith` at
  1.032 under the hot function after a special send has equal
  instructions and cycles and is the run's noise.
- **The geometric means below 1 are the float path's.** Without `floats`,
  K over P is 1.02 on the Mac and 1.01 on each device (computed by the
  main session from the tables). The C producer has no float path.
- The post-store check's conflict half is reached by no test: 0 calls in
  every configuration and kernel.
- The float path is taken only beside a SmallFloat literal or another
  float-path operation. A float loop over temps gains nothing.
- **A brief item was not run and not said.** "The whole VM suite on the
  lowering by hand" is in the brief's tests and in neither the hand-back
  nor the doc. The main session ran it on 71fea1e
  (`verify/suite-native-lowered.txt`): 757 of 758 tests pass. One fails,
  `theSmallFloatPathAllocatesNothing`: it asserts the interpreter's
  counter `smallFloatAnswers` at 300 000 and reads 0, because the
  lowering's float path answers inline and the VM never sees the
  operations. Its other three assertions hold (no allocation, no
  LargeInteger call, nothing boxed). The test assumes the interpreter;
  no gate runs it this way. Not fixed. No counter says the native float
  path was taken.
- One loaded sanitizer run of the new suites failed the interpreted random
  programs' `exhaustedReserve` ("taken > 0" read 0); two repeats passed, and
  the tier's sanitizer gate passed. The starting commit was not counted,
  and the module changed every seed's program. Cause not established.
- The Linux gate took 2217 s of its 3600 s bound (1086 before). Its plain
  VM piece printed `findings_skipped=1` where the loaded one printed 2:
  the plain piece's log holds 760 start lines against 885, and both ran
  532 tests with 527 pass lines. Lines are missing from the log. Why is
  not known.
- The iPhone's block ran at "serious" for 19 of 36 launches an arm, every
  arm alike. The bundle has no C-against-itself arm, so s is P against
  itself.
- `step1/size/sizes-1.txt` was deleted in the agent's cleanup and
  rewritten from its session's record. Step 1's sizes are not raw. The
  final sizes are the gate's (`check/native-cc.txt`).
- The iPad is left with the patched shell of the device rows.

## What was built

- **Step 0, the review's eight findings**, each with a test that failed
  first where one could (F3, F4 and F7 are quoted failing; F8 traps on the
  starting commit).
  - F1: the object holds `kajo_native_ref` in `__DATA_CONST,__kajo_native`,
    marked used. An executable linked with `-dead_strip` keeps the section
    and every function; a C control shows the used flag is what keeps it.
    Part 4 needs no linker option. `native-cc` checks it.
  - F2: counters of the store's three out-of-line halves on the run line;
    store steps in the random programs; two broken variants. Before the
    steps the counters read 0 in all 23 configurations.
  - F3 to F8: a method that cannot be packed is declined with a reason;
    the library is found by the executable's own path, never the current
    directory; options the lowering does not implement are refused;
    `native-cc` checks each `stlr` is followed by its `ldar`; a
    fall-through to a missing block and an empty text are refused.
- **Step 2, four switches of the lowering**, each on by default and in
  `--full`, each with a `--no-` option: the float path, a hot function
  after the five special sends with no inline path, a comparison and its
  conditional jump as one branch, the post-store check as two branches.
- **Step 3**: `kajo aot --producer cranelift` with no option is the subset
  rule with the four switches on.
- Tests: twelve new (758 in the tier); a float sweep of 33 000 answers,
  none differing across the interpreter, the C producer and the lowering;
  a float step and store steps in the random programs.
- Gates: a fifth configuration of the three native gates,
  `lowered-plain` (every method, the four switches off).

## What was measured

- **The Mac bar, every item met** (five launches an arm,
  `bar/mac-bar-table.txt`): `floats` 0.233 of the interpreter (1.01
  to 1.02 before); `st-closures` 1.083 of P (1.42 to 1.51 of C before); K product
  over P 0.915 by the geometric mean, K full over C 0.949.
- **Step 1's bounds** (`step1/`): the float path 0.233 on `floats`; the hot
  function after a special send 0.739 on `st-closures` for 3.0 to 4.6
  percent of text; the fused comparison 0.920 on `arith`; the split store
  check 0.890 on `storeheavy`. Not built: the poll as two branches (4.2
  percent), a hot function after every VM-run instruction (2 percent),
  the send helper, `speed_and_size`.
- **Starting positions that were wrong**: `st-closures`' cost is the
  continuation after a special send, not after an instruction the VM
  runs; `walk` on the iPhone is the core's clock, not instructions under a
  miss; `speed_and_size` is not a size lever. A float path on every
  arithmetic cost `arith` 20 to 24 percent through register allocation.
- **The devices** (`device/verdict-*.txt`, six arms, twelve kernels, three
  rotated runs): correct in every launch; `floats` 0.190 and 0.250 of the
  interpreter (1.08 before); `st:closures` 1.060 and 1.035 of P (1.34 of
  clang on the iPhone before).
- **The C producer's output is byte for byte the starting commit's**
  (`startbuild/c-identical.txt`).
- **The tier**: 758 tests plain-loaded and under the loaded sanitizer, 0
  reports; `arc-check`'s output equal line for line to the last tier's; the
  A/B's 1-worker rows 0.993 to 1.015 with instructions at 1.000; both
  matrices 159 rows with no failed launch, wrong checksum or fallback; no
  margin THIN or PAST. The tier is 29 minutes longer (10 688 against
  8939 s): the random shard 468 to 832 s, the Linux gate 1086 to 2217 s.

## Verified by the main session

From the files: every gate's line and commit, the test counts and
sanitizer reports per shard, `arc-check` against the last tier's file,
the A/B table, `shell-report.py --bar` over both matrices, the margins,
the Mac bar and both device tables against their raw rows, the rule's
time against step 1's files, step 0's failing-first runs, one quoted run
of each option, the tier tool's own test (226 checks). The iPhone's oracle
ring rows missed 11, 3 and 3 frames; the 32 of decision 81 did not come
again.

## Decided by the build agent, reversible

- The cost clause read against the control arm's spread (above).
- The float path beside a literal only.
- The remember variant by hand only: it traps as often as it fails the
  verifier.
- `native-cc` makes the Sample's image against a stand-in checkout.
- `walk` on the iPhone was measured after the choice was committed.

## Found, and not this record's

- `theSmallFloatPathAllocatesNothing` fails when the suite runs on the
  lowering's modules (above). The fix is the test's: read the counter
  only where the VM takes the path, and give the native float path a
  counter of its own. A step 0 item of the next part.
- On the iPhone native code's higher instruction rate runs the
  performance core 5 to 8 percent slower. The clause "slower than
  interpreted" can fail there for a reason no producer changes.
- On the iPad `walk` has two launch modes 16 percent apart. Part 1 saw the
  same move in one arm and left it unexplained.
- A change to the random programs empties the native test cache in every
  gate that uses it.

## Open questions

1. **The `walk` clause.** It is failed on the iPhone by what ships today,
   and on the iPad by a draw between two launch modes. Recommended: the
   clause "slower than interpreted" binds only on a kernel where P is not
   also slower than interpreted, and `walk` is run again on both devices
   with ten launches an arm, read by time and by cycles, under that rule
   written first. This changes a rule after its rows were read, so it is
   the owner's.
2. **Size.** The product module is 2.09 of P's text, about 2.5 MB more in
   an app. Recommended: a part of its own before part 5, bounding a helper
   for the slow half of a send only and cold functions compiled for size
   by a second `TargetIsa`. The other answer is to accept the size and
   move the threshold, which is the owner's to choose.
3. **The three changes the rule's text would reject.** Recommended: keep
   them. They take 7 to 26 percent off six kernels and cost `closures`
   about 3 percent. The next rule names the arm that measures its spread.
4. **What is built next.** Recommended: the `walk` rows first (an hour,
   the main session), then the size part by a build agent, with the main
   session writing the tier's core module's brief and model beside it.

## The owner's answers

2026-12-08, after question 1 was explained in plainer terms: "I'm making a
decision here, just remove the old code generator, and we can work on the
iPhone speed when the other work is done. Agree on the others."

1. The `walk` clause: neither option. The C generator is removed, and the
   device rule is no longer the bar for removing it. This replaces
   decision 81's answer 1 and decision 80's answer to its question 2. The
   iPhone's speed (`walk`: the core's clock under native code) is worked
   on after the other work is done.
2. Size: as recommended. A part of its own before part 5
   (`docs/modules/cranelift-release-size.md`).
3. The three changes the rule's text would reject: kept.
4. Next: the size part by a build agent, with the main session writing
   the tier's core module's brief and model beside it; then parts 4 and
   5.

The main session's readings of the answer, which the owner may correct:

- The ten-launch `walk` rows were recommended as the reading under a
  changed rule. With the rule no longer the bar they decide nothing now.
  They move to the later work on the iPhone's speed.
- The size part's result is reported. It does not hold part 5 back unless
  the owner says so.

What the answer costs, as known today: Release code that is slower than
interpreted on `walk` on the iPhone (as what ships is) and, on the iPad,
in the launches that land in the slow mode; a product module about twice
today's until the size part changes it; and with the C generator go the
oracle of the lowering's native sends and `native-cc`'s sanitized compile
of generated C. Part 5's brief says what stands in their place.

2026-12-08, later the same day, to the main session's question whether
the removal of the old generator still goes ahead if the size part cannot
bring the module near today's size: "Remove anyway". So the second
reading above is the owner's answer: the size part's result is reported
and does not hold part 5 back. The first reading (the ten-launch `walk`
rows move to the later iPhone work) was not answered and stays a reading.
Recorded with the size part's record (decision 83), because a build
agent's unverified commits sat on master when the answer came.
