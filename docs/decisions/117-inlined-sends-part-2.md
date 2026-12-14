# 117. Inlined sends, part 2: special sends

2026-12-15. Built by a build agent from 37e6cb3 (the brief:
`docs/modules/inlined-sends.md`, "Part 2: special sends"; as built and
the main session's check in the same file). Verified by the main session
while the owner was away, under a rule written before the agent started
(`~/kajo-scratch/inlining/v2/part2/verify/rule.txt`). The final code
commit is 63a7ef5; the core tier ran on c355131, whose later commits
change one doc file: `failed=0` in 11 146 s.

Two things were built. Compiled code now answers `size` and `at:put:` on
an Array and `//` and `\\` on two SmallIntegers itself, where it called
the VM before (the "forms"); these are on by default under the JIT. And
compiled code can make a special send (`=` on two Symbols, `size` on an
OrderedCollection) as an ordinary native send, with part 1b's inlining
behind it, where the VM would have made the send; this is built and off
by default.

## What is not met, said first

- **Special sends made in compiled code stay off by default**, though
  they are the larger gain. The rule written first
  (`~/kajo-scratch/inlining/v2/rule.txt`, sha256 8d1a692d...dd72,
  unchanged) names the forms alone. With the special sends on as well
  the kernel's 268 tests take 0.897 of the wall clock of everything off
  (0.873 with inlining too) and the development tests 0.947 (0.930),
  but `st-sends`, a kernel in which no special send is made, costs
  1.083 and 1.088 of the start's CPU against a bound of 1.021, in every
  launch (405 to 435 ms against 388 to 398). The rule allows no cost on
  any row.
- **Which instructions make `st-sends` slower is not read.** Its
  compiled code grows from 16 608 bytes to 22 500 with the forms and
  40 420 with the special sends, and its time grows with the bytes:
  against everything off the forms alone already read 1.034 there (a
  control row by the rule, and level with the start, 1.003, because
  everything off is 3 percent faster than the start on that kernel).
  The row is 0.38 s long, so the main session looked whether the cost
  is paid once a launch or every loop (three launches an arm,
  `verify/c1-look.txt`): the worker itself runs 9.9 percent more
  instructions and 13.4 percent more cycles with the special sends on
  (1.5 and 2.7 with the forms alone), while the compile thread's CPU
  grows from 5.6 to 11.6 ms of a run that grows by 40. So it is paid
  every loop, in the code the hot loop runs, though no special send is
  made; the short row is not the reason. The likely shape, not shown:
  each special site's slow block now holds a whole send, and in
  Cranelift a block that is rarely taken still costs the common path
  its registers (decision 82's lesson).
- **The rule ran three times.** In the first two the part's own code
  with every switch off was slower than the start (`st-closures` 1.116
  and 1.195 of the start's CPU): step 0's counter of calls into the VM
  sat in the wrappers every such call passes, first as a count, then as
  a test of a pointer. It is now in wrappers of its own that the
  interface table holds only when the count is asked for
  (`KAJO_JIT_TALLY=1`). Run 3, on that code, decides; all three runs
  name the forms. The rule's file, the reader and the launcher did not
  change between runs.
- **Everything off against the start is a hair inside its bound** on
  the development tests' CPU: 1.0141 against 1.0150 in run 3.
- **One commit had failing tests** (4310a70, the default's flip: the
  special sends' tests counted calls the forms now answer); 63a7ef5
  fixed it. The commits are not one a form.
- **Not reached by any test**: the post-store check's half of the
  `at:put:` form (a receiver being relocated), a stepped Process at a
  special send, a callee replaced while a worker is held inside a
  special site. The broken variant with no post-store check is
  driven by no VM test.
- **The 8 to 10 MB of decision 116 are half explained.** With inlining
  on the allocator's zones hold 4.2 MB more on the kernel's tests and
  8.4 MB on the development tests, memory made and freed during the
  run; the code region grows 0.2 MB. About 4.8 MB of the kernel tests'
  difference is not split.
- **The default is on wherever the hot JIT runs**, the Kajo app and a
  generated app's Mac Debug build included, and the rule's rows were
  `kajo test` rows. No app row was measured with the forms.

## What was built

Step 0:

1. **A count of the calls compiled code makes into the VM**, by
   special selector, by instruction and by primitive, off unless
   `KAJO_JIT_TALLY=1`. With everything off the kernel's tests make 39.4
   million calls for special sends, 12.3 million for instructions the
   VM runs and 19.8 million through the primitive helper.
2. **The serving test's no-reply** (the tier of decision 116 and the
   weekly run of 2026-12-14). A test beside it held the main thread; a
   forcing seam (`KAJO_MAIN_HOLD_S`) fails the serving test on the
   start with the tier's own line. The five suites whose tests take the
   main thread now sit under one serialized parent suite
   (`MainThreadSuites`) and run one at a time; the forcing run passes 3
   of 3.
3. **Where a launch's memory is** (`KAJO_MEMORY_LINE=1`), read for the
   8 to 10 MB above.

Step 1, the forms (`KAJO_JIT_SPECIAL_FORMS`, on by default): `size` on
an Array or a ByteArray below the long form's sentinel; `//` and `\\`
on two SmallIntegers, a zero divisor and `minVal // -1` left to the VM;
`at:put:` on an object whose class is exactly Array, not read-only, the
index in bounds, with the compiled store's own barrier steps, and every
slow half sent back to the VM as a whole `at:put:`. Each takes the
cases the VM's fast path takes and no others. `class` was left as it
is.

Step 2, the send (`KAJO_JIT_SPECIAL_SENDS`, off by default): where the
VM's fast path would not answer and would send (the receiver is no
number for arithmetic and comparison, no Array or ByteArray for `at:`,
`at:put:` and `size`), compiled code makes the send as its plain sends
do, with the selector from the image's special-selectors table, and a
worker's guesses for such a site make it an inlining site of part 1b.
No protocol changed and the model is unchanged.

The native interface is version 6 and the facts version 4, so every
older module is refused at the bind.

## Measured

The rule's run 3 (nine launches an arm, the arms rotated, one worker,
`--jit hot`; ratios of everything off unless said):

| | forms | forms and sends | all three |
|---|--:|--:|--:|
| kernel's tests, wall | 0.961 | 0.897 | 0.873 |
| kernel's tests, CPU | 0.981 | 0.972 | 0.973 |
| development tests, wall | 0.975 | 0.947 | 0.930 |
| development tests, CPU | 0.971 | 0.957 | 0.938 |
| `st-sends`, CPU, of the start | 1.003 | 1.083 | 1.088 |
| `st-closures`, CPU | 0.523 | 0.529 | 0.529 |
| micro kernel of special sends, CPU | 0.619 | 0.293 | 0.234 |

`st-closures` halves because its loop is `\\`. Calls into the VM for
special sends on the kernel's tests: 39.4 million with everything off,
21.7 with the forms, 2.1 with the sends, 2.0 with inlining. What is
left after all three: the primitive helper's 19.4 million calls, 12.1
million instructions the VM runs (`pushClosure` 6.9, `class` 3.0), and
786 000 `value`s on closures whose block has no compiled code.

The tier's A/B of the interpreter against the start reads 0.995 to
1.002 at 1 worker; the main loop lies at 32 mod 64 on the start and 0
on the head. The agent's A/B under `--jit hot` with the three switches
off: no row past the control's spread.

## The main session's check

- Its own reader of the rule, written from the rule's text, gives the
  agent's ratios to four digits and the same verdict on all three runs.
- Its own launches of the kernel's tests with the agent's binaries
  (off, forms, start; twice, rotated): the forms read 0.953 of the wall
  clock and 0.979 of the CPU of off (the agent's 0.961 and 0.981), off
  1.002 and 1.009 of the start. Its own count: 39 370 506 calls for
  special sends with everything off and 21 698 788 with the forms (the
  agent's 39.36 and 21.75 million).
- The three forms and the special send's lowering were read beside the
  VM's fast path, case by case; no fault found.
- The new suites once in a debug build (38 tests with part 1b's, the
  broken variants in the suite failing their checks), and the two
  by-hand variants: no bounds check fails the heap verifier; the wrong
  argument count answers wrong.
- Its own disassembly diff of the hot path's objects, 37e6cb3 against
  63a7ef5: 424 functions compared, 421 the same, `interpret` (1543
  lines) and the four plain wrappers among them; 3 differ
  (`Interpreter.init(image:)`, `Interpreter.destroy()`, an outlined copy
  of `NativeBinding`: the worker's new last field); 10 unpaired, the
  counted wrappers with their thunks and `makeNativeInterface`. The
  agent's numbers exactly.
- The tier from its files: every gate `leftover=0`, no THIN and no PAST
  margin. Three gates were shorter than in decision 116's tier and the
  hand-back said why was not established: `seeded` and `test-release`
  had warm builds (0 and 11 compile lines against 14 and 24; the tests'
  own time 40.3 against 39.7 s and 96.3 against 97.5 s), and the soak
  ran the same fourteen tests and one more.
- Three small errors in the hand-back, none of them changing a
  verdict: the iPhone's ring rows missed 3, 7 and 4 frames (it said 7
  and 4); the tier has 25 gate lines (24); the Linux pieces ran 726
  tests (725 was the count by hand, two commits earlier).

## Decided by the main session (the owner may reverse each)

- Recorded as it read: the forms on by default under the JIT, the
  special sends and inlining off.
- The next step is small and is about `st-sends` alone: its hot
  function disassembled with and without the special sends, to name the
  instructions; then the special send's block made small (one tail call
  of the shared send helper, as a cold function's sends are since
  decision 83, is the first candidate), and the same rule run again to
  decide the special sends.
- After it: the primitive helper's calls and closures made in the VM,
  the two largest kinds of call left; then the foreign-function
  interface with libffi.
- A cost on a short row is read as once a launch or every loop, by the
  worker's own instruction count beside the compile thread's CPU,
  before its cause is argued.

## Found and not fixed

- `scripts/shell-report.py` counted 7 `hog` rows in the iPhone's matrix
  where the file holds 6: one line ends in two carriage returns and the
  empty piece is counted as a row. Nothing was missed.
- The gate `jit-default` prints "special forms on 4 of 2": each
  summary's native event is printed twice and counted twice, and the
  check asks for at least 2. So one summary of the two with the forms
  on would pass it; with both off it fails, which is the planted run
  the agent made.
- `DevelopmentAnswersTests`' two tests that take the main thread are in
  the tools phase and under no serialized parent. Their two no-replies
  to `session.open` (decisions 102 and 114) may have the cause step 0
  found; not shown.

## Not verified

- The agent's Linux, sanitizer, seeded and release runs by hand were
  read, not repeated.
- Which instructions cost `st-sends`; the main session's look is three
  launches an arm of one kernel.
- The forms in an app, on a device (none runs a JIT) or over a long
  session.
- The 4.8 MB.
- Nobody but the agent and the main session has read the forms'
  lowering.

## The owner on naming and the desktop's default (2026-12-14)

While the agent's tier ran the owner wrote: "I think we should change
the Release image term to Native image or something. I think the JIT
would in most cards be the better default on the desktop" ("most
cases*", the next message). The main session answered with what the
two words name today (a "release image" is the image's lock: no
development protocol, no installing or defining, no compiling in the
process; code made ahead of time is already called the "native
module"; a generated app's Release configuration does both) and
recommended two names for two things, "sealed image" for the lock and
"native" for code made ahead of time, with a shipped Mac app choosing
its engine. The owner: "I'll think on this a bit more, carry on with
the other stuff". Nothing was renamed or built. The note is
`~/kajo-scratch/naming/owner-note.md`.

## For the owner

Nothing blocks. The naming question above is with the owner.

## Correction (2026-12-15)

"At most a fifth of the 40 ms can be the later publication" (in the
module doc's check, and behind this record's "paid every loop")
counted the compile thread's CPU, 6 ms more. The publication's time is
the thing: with the special sends on the last publication of
`st-sends` comes 11 ms later (48.3 against 37.1 ms), so on the short
row up to about a third is paid once a launch. A row ten times as long
settles it (the main session's launches after the record,
`~/kajo-scratch/inlining/v2/part2b/look/c10.txt`): with the special
sends on 1.112 of the time and 1.089 of the worker's instructions, 17.7
instructions more an iteration; with the forms alone 0.997 and 1.000.
So the special sends' cost is paid every loop, and the forms' 1.034 on
the short row was paid once a launch. The verdict does not change.
The likely shape this record named is narrowed: a scratch lowering
that marks the special send's blocks cold runs the same instructions,
so it is not where the blocks lie.
