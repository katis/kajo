# 118. Inlined sends, part 2b: the special send's block

Date: 2026-12-15. Built by a build agent from 8b4d3ba in ten commits
(08634c1, d4a4011, 09890c4, d754eee, 9db0de6, 7d11f80, 4ee44f0 the final
code commit, c775e9d, f38f265, c7ec5bb), verified by the main session
with a reader, a build, launches, test runs, a disassembly diff and a
reading of its own while the owner was away. The module's doc is
`docs/modules/inlined-sends.md` ("Part 2b as built", "The main session's
check of part 2b"); every raw file is under
`~/kajo-scratch/inlining/v2/part2b/`.

## What is not met, said first

- **The core tier read `failed=1`** in 10 957 s on f38f265 (code
  4ee44f0) and was not run again. The one failure is `matrix-iphone`,
  66 s, at the iOS shell's build before any row: xcodebuild found no
  device. The cause is the machine's, not the part's: Xcode updated
  itself from 27.2 (27B52) to 27.3 (27C47) at 02:38, while the agent
  worked (the kept tool records say 27.2 until 2026-12-14 14:13 and 27.3
  at 03:12), and the new Xcode's device components are not installed
  ("CoreSimulator is out of date. Current version (1174.21.0) is older
  than build version (1215.3.0)", the CoreDevice plug-in fails to load;
  the system's two frameworks are of 2026-11-03). A `devicectl list
  devices` of the agent's did not answer in 120 s. Installing them needs
  an administrator; nobody answered or installed anything. The iPhone
  matrix is not measured. What it could have shown is small: no Swift of
  the hot path changed (433 functions of 433 the same), `kajo aot`'s
  objects are the start's byte for byte, and the iPhone carries no
  compiler.
- **The tier's `apps` and `new-check` ran on Xcode 27.3**, the first
  gates of the project that did, and passed; nothing was read for what
  the new Xcode changes.
- **The rule's block ran on 7d11f80, not on the final code commit.** The
  rule says a block is run again on the final code commit; 4ee44f0
  differs from 7d11f80 in the two defaults the block decided, and every
  arm spells its switches out. The main session's own launches of the
  head with nothing set agree (below); by the letter the clause is not
  kept.
- **The default is on wherever the hot JIT is** (`kajo test`, a serving
  `kajo`, the Kajo app, a generated app's Mac Debug build) and no app row
  was measured, as with the forms in decision 117. The footprint reads
  1.7 percent more on the kernel's tests and 1.5 on the development
  tests.
- **One random suite is thin by its rate.**
  `randomProgramsAgreeWithTheirModelUnderTheHotJitInliningReplacingMethods`
  under `collectEveryAllocation` takes seeds until a group is unbound for
  a dependency and fails at 300. Six kept runs of its present form read
  200, 200 (part 1b, by hand), 94 (part 2's tier), 258, 161 and 200 (this
  part; 200 in the tier, 680 s of `tsan-load`). The agent called it
  growing since the default changed; it read 200 twice before. Not driven
  here.
- **`k_special_send` has a frame on every call** (two pairs saved and
  restored, about eight instructions, 19.6 million calls on the kernel's
  tests). No second candidate was built; the first met the bar.
- **Sites with an inlined callee keep the whole send in the method** (69
  of 937 special sites on the kernel's tests, 70 of 1052 on the
  development tests). A hot function with such a site still has the
  uses step 1 found; what that costs was not measured apart.
- **The agent's own A/B has four rows past its control by the letter**:
  interpreted `alloc` at 1 worker 1.011 at equal instructions, `st-sends`
  at 8 workers 1.087, and under `--jit hot` at 8 workers `arith` 1.094
  and `sends` 1.070, which are rows of 44 and 127 ms. The tier's own A/B
  is inside its control (0.994 to 1.003 at 1 worker, 0.980 to 1.016 at
  8), the loop at the same place on both sides.
- **Step 0's item 4 found no cause.** A main thread held for 70 s did not
  make `session.open` wait in either test that had lost its reply
  (0.007 s both), so the two tests were not nested and the two no-replies
  of decisions 102 and 114 stay unexplained.
- **Step 1 read the object front's code** for the compile thread's dumped
  facts, not the bytes the memory front wrote.
- **Step 0's three tests pass on the start too**; they reach paths, and
  their failing evidence is each one's broken variant, a test of the
  suite.

## What was built

- **Step 0.** `jit-default` counts each summary once, by its `native: `
  line, and asks for exactly two (on the start's check three cases that
  must fail passed). `shell-report.py` makes no row of a piece with no
  field (a fixture of two rows read three). `SpecialPathsTests`, six
  tests, reach by holding the state the three paths part 2 left: the
  `at:put:` form into an Array held RELOCATING (the VM's store waits and
  lands in the new body; with `LOWER_BROKEN_FORM_NO_CHECK` it is lost), a
  Process stepped just before a special send (the frame goes to the
  interpreter; with `goOnIgnoresStops` the send is made in compiled
  code), and a callee replaced while a worker is held inside VT_SPECIAL
  at an inlined special site (the worker goes on interpreted; with
  `depDeathKeepsGroup` the loop's code runs on and the verifier names
  the dependency).
- **Step 1, which instructions.** The compile thread's facts for
  `st-sends` were dumped by a scratch patch and lowered with the forms
  alone and with the special sends; a walk of the two disassemblies along
  the loop's path gives 84 against 91 instructions in the function up to
  the send and 44 or 46 against 55 or 56 in the one after the return,
  17.67 more an iteration against the counters' 17.7. They are register
  copies of the function's two parameters and, in the second function, a
  frame for one callee-saved register. No instruction of a slow block
  runs: the whole send emitted in every special site's slow block gave
  the parameters more uses and the allocator split their ranges.
- **Step 2, the block made small.** Under `LOWER_SPECIAL_SENDS` a special
  site with no inlined callee flushes its operands and tail-calls the
  shared `k_special_send` with three words, the shape `k_special`'s own
  call has. The function reads the receiver, makes the test the VM's fast
  path makes for the selector's kind, and goes to `k_special` or makes
  the send with `k_send`'s body (factored into `send_helper`, its code
  unchanged). It holds no ordinary call and is defined only with the
  flag. `SpecialSendHelperTests` reach its four ways out by counters.
- **The defaults.** By the rule written first
  (`~/kajo-scratch/inlining/v2/part2b/rule.txt`, sha256 537b8684...2a34e,
  unchanged) both candidates pass and the one with the lowest wall clock
  on the kernel's tests is named: the forms, the special sends and
  inlining are on by default under the JIT (4ee44f0;
  `KAJO_JIT_SPECIAL_SENDS=0` and `KAJO_JIT_INLINE=0` turn them off). The
  defaults' test, `formsRuntime` and `jit-default`'s check changed in the
  same commit.
- The interface version (6) and the facts' version (4) are unchanged; no
  protocol changed and the model is as it was.

## Measured

The bar, `st-sends` at ten times its length, the worker's instructions
with the special sends over the forms alone: 1.0015 (three launches an
arm; part 2's code read 1.089). The hot paths are the forms' code
instruction for instruction.

The rule's block (315 launches, five arms rotated, nine an arm; ratios of
the forms alone):

| row | special sends, wall | CPU | with inlining, wall | CPU |
|---|---:|---:|---:|---:|
| the kernel's 268 tests | 0.935 | 0.953 | 0.897 | 0.947 |
| the development tests | 0.970 | 0.956 | 0.945 | 0.929 |
| `st-sends` | 0.997 | 0.995 | 0.991 | 0.993 |
| `st-sends` at ten times | 1.001 | 1.001 | 1.000 | 1.000 |
| `st-ivars` | 1.007 | 1.010 | 0.996 | 0.999 |
| `st-closures` | 1.010 | 1.010 | 0.998 | 0.999 |

The four kernel rows are controls for both candidates (no special send
made, none inlined). Against the start the highest row is `st-closures`
at 1.009 under a bound of 1.018. The only near clause is a control's.
The twins against the start are inside their bounds on every row. The
candidate against part 2's code, both with the special sends on: wall
1.004, CPU 0.963 on the kernel's tests.

## The main session's check

Under a rule written before the agent started
(`verify/rule.txt`).

- The lowering's diff read whole: the shared function's tests are the
  inline code's and the VM's fast path's, kind by kind; the words it
  hands to the send are the words a send in a cold function hands
  `k_send`.
- Step 1's count read in the agent's two traces: seven more register
  moves in the first function; in the second a pair and a register
  stored and loaded, the frame pointer set, five more moves and a branch;
  18 and 17, 17.67 an iteration.
- A reader of its own over the agent's block (`verify/rd2b.py`,
  `read-mine.txt`): every ratio to four digits, both candidates pass,
  the default the same, the same one near clause.
- A build of the head and launches of its own (`verify/z.txt`): on the
  ten-times row the special sends read 1.0001 and 1.0002 of the forms
  alone in instructions; on the kernel's tests the head with nothing set
  reads `jitSpecialSends=1 jitInline=1` and 0.892 of the wall clock and
  0.949 of the CPU of the forms alone, 0.900 and 0.951 of the start (two
  launches an arm).
- The new and changed suites in a debug build: 43 tests in 5 suites
  passed. `scripts/lower-build.sh test` 33 of 33;
  `scripts/check-tier-test.sh` 277 checks.
- Its own disassembly diff, 8b4d3ba against 4ee44f0: 433 functions
  compared, 433 the same, `interpret` among them (1543 lines).
- The tier from its files: every gate `leftover=0`, no THIN and no PAST
  margin, 720 tests in the VM shard and 734 in each Linux piece, the Mac
  matrix's counts counted again (10 frames missed in 3 `scenarios` rows,
  12 in part 2's). The three gates that took much longer than in part
  2's tier are explained from their files: `test-release` and `seeded`
  built from cold (145 and 152 s of build), `tsan-load` by the thin
  suite's 200 seeds.
- Xcode's update read from the kept tool records and the application's
  folder time.

## Decided by the main session (the owner may reverse each)

1. Recorded with the tier as it read. The iPhone matrix is not run alone
   afterwards: the next core tier's, or the weekly run's, is the next
   one, once Xcode's components are installed.
2. The default stays as the rule names it.
3. The next part is the primitive helper's calls and the closures made
   in the VM. Its step 0: the thin random suite driven by a forcing test
   and taken out of the seed chase under `collectEveryAllocation`;
   `k_special_send`'s frame removed if a bar on the kernel's tests says
   so; a gate run's record of Xcode's version at its start and its end.
4. The rule's change that counts a gain in the wall clock decided
   nothing here: both candidates gain in both quantities on both rows.

## For the owner

One thing, and it blocks device runs only: Xcode updated itself to 27.3
in the night of 2026-12-15 and its device components need installing
(opening Xcode once offers it). Until then the iPhone and iPad gates
fail at their build and the weekly run will report no device measured.

## Not verified

- The agent's runs by hand under the sanitizer, in a release build, on
  Linux and under seeds, and its `kajo aot` comparison: read, not
  repeated.
- What Xcode 27.3 changes for the apps beyond their gates passing.
- Why the two rule binaries build images of different bytes from the
  same sources (the agent's note; decision 84 has the same open item).
- The special sends and inlining in an app, on a long session or under
  load beyond the suites.
