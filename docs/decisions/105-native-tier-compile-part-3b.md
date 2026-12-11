# The native tier, compiling in the process, part 3b: where the main loop lies, and the entry at a block's `value`

2026-12-11. Built by a build agent from bcbcac2 under the brief "Part
3b: what part 3a left, and the entry at a block's `value`" of
`docs/modules/native-tier-compile.md`. Verified by the main session from
the files and with runs of its own under a rule written before the
hand-back came (`verify-3b/rule.txt`, 14:22), while the owner was away.
What was built, with every table, is "Part 3b as built" in the module's
doc; this record says what it comes to, what the main session checked
and what it decided. The owner's answer of the same day is recorded
with it.

The part did four things: it found why interpreted code got 1 to 3.4
percent slower in part 3a, it made two thin tests drive what they
assert, and it lets the interpreter enter compiled code when it
activates a block.

## What is not met, said first

- **The tier reads `failed=1`** (9846 s on f1bc09d, the final code
  commit, which changes a test file; the last change under `Sources/` is
  b29d05d). The failure is in `tsan-load`, on a tools test the part does
  not touch, `ToolsTests.aClassDefinedIntoATagFromTheBrowserMovesWithItsTag`:
  the removal of its probe class was refused once ("the Process 203
  holds ToolsTagProbe on its stack (DevSession>>[]): try again when it
  has let go"), the test asks once, and its wait ran out (60.05 of 60 s
  quiet). Counted by the agent under a rule written first, the test
  alone under the sanitizer beside twelve loops, the start and the head
  interleaved: 0 of 3 failed on each. By that rule it is not the
  part's, and the tier was not run again. The counted layout is not the
  gate's.
- **The interpreted cost is explained and not removed.** Nothing pins
  where the main loop lies. The part's own code happened to move it
  back, so the tier's A/B reads the head 1 to 3.3 percent faster than
  its start on the interpreted rows at 1 worker; that gain is as
  accidental as part 3a's loss was.
- **What the product's own build pays is not known.** Every row of the
  explanation is from the A/B's aligned builds, where the loop started
  at 0 or at 32 mod 64. The plain release `kajo` of the head, the build
  that ships, has it at `0x10003100c`, 12 mod 64 (the main session's
  reading). No row says what that costs.
- **What in the CPU dislikes the address is not shown.** The cost
  follows the address; no build aligned `interpret` alone, and no
  counter below cycles was read.
- **The proposed alignment flag is not free: it costs `floats` 2
  percent.** `floats` follows the loop's address in the padded builds
  (1.025 under part 3a's head and 1.018 under the start's code at the
  head's address; 1.000 and 1.004 under the two padded heads), and
  reads 1.019 under the head with every function aligned to 64 bytes,
  where `interpret` is at 0 mod 64. So with every function aligned,
  some other function's place costs it, and which one is not known.
- **Part 3a's commits were not measured one by one.** The agent's rule
  ended at its second clause, and the main session's rule asked for it
  (R3 d). The start's own code moved to the head's address carries the
  whole cost, which says more than the commits one by one would have.
- **Entering blocks bought about 1 percent on the two test rows and
  nothing on the kernels.** Every interpreted activation of a compiled
  block is now entered (603 000 a run of the kernel's tests), and each
  returns to an interpreted caller and leaves compiled code again
  (crossings out 6.51 million against 5.88).
- **The block entry's check costs interpreted `closures` 1.1 percent in
  cycles** (two loads and a branch after each interpreted closure
  activation; `specialSend` spills 10 words where it spilt 7).
  `st-closures` reads 0.998.
- **The random programs enter no block** (0 in twenty release runs of
  both hot suites): a block there is reached from compiled code. The
  forcing tests hold the entry.
- **Step 0b's rate after the change is arithmetic from twenty runs.**
  The agent's own forcing test failed the first tier (2000 iterations
  with a stop at every poll did not end in 120 s in the loaded debug
  suite); it runs 200 now, 102 of 600 s in the loaded sanitizer gate.
- **Step 0c's quiet case was not forced** (a kernel that stops making
  progress).
- **One margin is THIN for the third tier in a row and growing**:
  `protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited` 290 of
  300 s under the loaded sanitizer (251, then 262, then 290). Not the
  part's.
- **No row was measured on a quiet machine** (`lghub_updater` at 9 to 26
  percent of a core, `trustd` 5 to 16; OrbStack's helper at 34 percent
  at the start of the main session's own run).

## Why interpreted code got slower in part 3a

The owner asked for this (below). The answer by the main session's rule
(R3): **explained as placement; the mechanism is not named.**

The interpreter's main loop, `interpret`, did not change in part 3a. It
moved. Part 3a added code to `Headless.swift`, whose object the linker
places just before the dispatch loop's, and the loop's first
instruction went from `0x10003a3c0` to `0x10003ad60`: 2464 bytes on,
from the start of a 64-byte line to the middle of one. The same
instructions at that address take 1 to 3 percent more cycles.

The agent's experiment, under a rule written at 12:15:57 before its
first row (12:31): seven aligned builds, the twelve kernels at 1
worker, five runs with the arms' order rotated, 420 launches, checksums
equal. Median cycles against the start, instructions within 0.03
percent on every row:

| Build | `interpret` mod 64 | sends | st-sends | storeheavy | arith | ivars | st-closures |
|---|--:|--:|--:|--:|--:|--:|--:|
| the start, built again | 0 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 0.999 |
| part 3a's head | 32 | 1.029 | 1.032 | 1.016 | 1.013 | 1.010 | 1.014 |
| the head, a dead function before the loop | 0 | 1.000 | 1.005 | 1.001 | 1.000 | 1.003 | 1.000 |
| the head, a dead function of another size | 0 | 1.000 | 1.002 | 1.001 | 0.998 | 1.000 | 1.009 |
| the head, every function aligned to 64 bytes | 0 | 1.003 | 1.003 | 1.002 | 0.999 | 0.999 | 0.993 |
| **the start**, a dead function moving its loop to the head's address | 32 | 1.030 | 1.033 | 1.018 | 1.013 | 1.011 | 1.006 |

- The start built twice differs by at most 0.47 percent, so the cost is
  six times the spread on `sends`.
- Three layouts of the head with the loop back on a 64-byte boundary
  read as the start does.
- The start's own code, with none of part 3a in it, is as slow as the
  head once its loop sits at the head's address.
- Every padded build is its base instruction for instruction in all 411
  checked functions (the aligned one once its padding is taken out).
- Decision 90's three "near" rows (`arith`, `ivars`, `st-ivars` 0.7 to
  1.8 percent slower twice at equal instructions) are this too.

The main session read the rule's time, the addresses and the 420
launches, not the agent's table, and ran the two-arm form itself:

R3, the main session's own run (r3-rows.txt, 2026-12-11 17:49, read by scripts/r3-read.py into r3-read.txt): part 3a's head (bcbcac2) built twice by the main session as the A/B builds are, as it is (H, `interpret` at 0x10003ad60, 32 mod 64) and with the agent's `Hpad.diff` (a dead function in `Headless.swift`; `interpret` at 0x10003b3c0, 0 mod 64); `sends` and `st-sends` at 1 worker, five launches an arm, the arms alternating. H over Hpad in median cycles: `sends` 1.030 (the agent's rows 1.029 against 1.000), `st-sends` 1.027 (1.032 against 1.005); instructions 1.0000 and 0.9997; checksums and send counts equal; no launch of H is as fast as any launch of Hpad on either kernel. It agrees by the rule (the same sign, within half the effect). Beside it at the start: OrbStack's helper at 34 percent of a core and a load of 8 from the builds just ended.

The tier's A/B is the same effect the other way round: its base
(bcbcac2) has the loop at `0x10003ad60` and its head at `0x10003ad80`,
0 mod 64, and the head reads 0.967 to 0.991 on the same rows.

## What was built

- **Step 0b.** The two hot random suites under `stopEveryPoll` took 15
  to 207 seeds of their 300 for a first entry at a send in twenty
  release runs of the start (about one failing run in 60 by the rule's
  arithmetic). That configuration is excepted from the entries
  assertion, as `preemptEveryPoll` is, and
  `HotTests.anInterpretedSendEntersWithAStopAtEveryPoll` forces an
  entry at a send with a stop at every poll and asserts it.
- **Step 0c.** The relocation kernels' wait is on the kernel's own
  progress (stops, marking cycles begun, young collections), with a
  quiet bound of 120 s (600 under the sanitizer) and a ceiling of 1800
  s (3600), each with its own message. A forced slow run failed the old
  deadline at 180 of 180 s with the kernel still progressing and passed
  the new wait (232 s, the longest quiet stretch 6.4 s). Test code
  only.
- **Step 1.** After the interpreter activates a closure
  (`specialSend`'s `value`, `value:` and `value:value:`, primitives 80
  to 84) it calls `blockEntry`: two loads, then the out-of-line
  `enterBoundBlock`, which runs the send's own decision (`enterDecide`)
  on the block's frame. No change to `interpret`, the lowering, the
  native interface or the model. Twelve tests, each asserting its
  count.

## What the main session checked

- **R1, the tier**: `check-2/gates.log` line by line; every gate rc 0
  with `leftover=0` but `tsan-load`; the failing test's line and the
  agent's count read.
- **R2, the dispatch loop**: the disassembly diff of 14:35 is newer
  than the last change under `Sources/` (b29d05d, 13:32): 411 compared,
  408 the same, `interpret` among them; the three that differ
  (`specialSend`, `specialFastPath`, `activationPrimitive`) carry the
  block check.
- **R3**: above. Its clause (d) was not run as written.
- **R4**: the forcing test asserts `entered > 0` and more than 10
  stops; 102 of 600 s in the tier's loaded sanitizer gate.
- **R5**: 6f867de changes one test file and the doc; the relocation
  margins read 0.07 to 0.12 of their ceilings and 0.09 to 0.11 of the
  quiet bound in the sanitizer gate.
- **R6, by reading**: no fault found. `enterBoundBlock` goes on only
  for a fresh frame at pc 0 whose method has a line; the decision is
  the send's, in the send's order (inside native code, the host's
  frame, stepping, a waiting interrupt, then the line through
  `nativeResume`, which the driver reads again before it enters). A
  stack overflow's second activation comes back through the same
  callers and is checked there. With no `--jit` the check is one load
  of a nil pointer.
- **R7**:

  R7, the main session's own run (r7/, 2026-12-11 17:50 to 17:51, the checkout's plain release `kajo` built from a62fa7a): the kernel's 268 tests at 1 worker, three launches an arm alternating, every test passing in every launch: interpreted 5273 ms of test run (5.32 s wall, 5.20 s CPU; the agent's 5265, 5.31, 5.19), `--jit hot` 3941 ms (4.09 s wall, 4.88 s CPU; the agent's 3980, 4.11, 4.94), blocks entered 473 000 to 595 000 a launch and none left interpreted (the agent's 603 000), crossings out 6.3 to 7.3 million; with `KAJO_JIT_ENTRY=0` one launch read 4408 ms with no block and no send entered. `st-closures` at 1 worker, three launches an arm: interpreted 3231 ms, `--jit hot` 1470 ms (the agent's 3248 and 1579; 7 percent under, inside the rule's 10), checksum 210210000 and 240 004 sends in every launch of both arms, no block entered (its blocks are reached from compiled code), 1843 ms with the entry off. It agrees by the rule.

- **R8**: `just model-check` rc 0, 87 tests.

  The part's suites by the main session in a plain debug build of a62fa7a (`swift test --filter BlockEntryTests --filter HotTests --filter RelocationKernelTests`, `r8-suites.txt`): rc 0, 35 tests in 2 suites and the relocation kernels' three, none failed; the forcing test read `entered=200` of 200 sends with `stops=401` in 3.4 s; the relocation kernel's wait read 46 s with a longest quiet stretch of 4.6 s of 120.

- **R9**: the doc's diff from bcbcac2 is one hunk at the file's end;
  nothing above "Part 3b as built" changed.
- **R10**: the hand-back's numbers read against `hunt/read1.txt`,
  `measure/run2/read.md`, `runs/0b-before/read.txt`,
  `runs/0b-after/read.txt`, `runs/0c/` and `check-2/margins.md`; none
  differs. The by-hand gates ran on 9753373, whose code is the final
  commit's (the later commits change one test file).

## The owner's answer (2026-12-11)

To decision 104's question (should `--jit hot` become the default for
`kajo test` and the development hosts on the Mac; recommended: not yet,
until the interpreted cost is explained): "yes it should, but I do want
an explanation for the slowdown".

The main session's reading, which the owner may correct: the hot JIT
becomes the default for development on the Mac, and "cause not
established" was not an acceptable end for the slowdown. The
explanation is above. The default is not built yet.

## Decided

By the main session; the owner may reverse each.

- Recorded with the tier at `failed=1`: the failure is counted and is
  not the part's.
- The block entry stays (the agent's question 2). It is the half of the
  entry part 3a left out, and inlining removes the crossings that eat
  its gain.
- The main loop's place is pinned (the agent's question 1) in the next
  module, a small core one, briefed with the owner's default: the
  product's own build is measured first (where its loop lies today and
  what that costs), then the pin (function alignment, an order file, or
  both, with `floats` watched), then a gate that fails when the loop
  leaves its boundary, in the product's build as well as the A/B's.
- `--jit hot` as the default is in the same module for what needs no
  signing decision: `kajo test` and the command-line development target
  on the Mac, with a way to turn it off and the interpreter as the
  answer wherever code cannot be made (a release image, no lowering, a
  refused region). The Mac apps (the Kajo app, a generated app's Debug
  build, the shells) link no lowering and are not signed to run
  generated code; that half goes to the owner as a question with its
  options worked out, before anything is built for it.
- The tools tag test asks for its removal again after a refusal, and
  the thin protocol margin is read and fixed, both as step 0 of that
  module.
- Inlining (ADR 0016) follows it.

## Not verified

- What the plain release build's loop address costs, before or after
  part 3a.
- The mechanism one level below "the address".
- Which function's place costs `floats` 2 percent when every function
  is aligned to 64 bytes.
- Which request's Process held the class in the tools failure.
- The tools test's rate in the gate's own layout.
- `--jit hot` in an app, on a device or on a long session.

## Files

`~/kajo-scratch/native-tier-compile/part3b/`: the prompt, the rules
with their times (`rule/`: the hunt's, step 0b's, step 0c's), the hunt
(`hunt/`: `run1.txt`, `read1.txt`, `verdict.txt`, `addresses.txt`, the
disassembly comparisons), the patches never committed (`patches/`:
`Hpad.diff`, `Hpad2.diff`, `Spad.diff`, `reloc-seam.diff`, the two
forms of step 1), the runs (`runs/`: `0b-before/`, `0b-after/`, `0c/`,
`disasm-2/`, `tsan-new/`, the block tests), the forms' reading
(`step1/`), the measurement (`measure/run2/` with `read.md`), the gates
by hand (`gates/`), the first tier as it stopped (`check/`) and the
second (`check-2/`), the tools test's rule and count (`thin-tools/`),
the start against itself (`ab-control/`) and the scripts.
`~/kajo-scratch/native-tier-compile/verify-3b/`: the main session's
rule with its time, the owner's answer as noted (`answer-note.txt`),
its two builds' addresses (`build/addresses.txt`), `scripts/`,
`r3-rows.txt` with `r3-read.txt` and `r3-result.txt`, `r7/` with
`r7-result.txt`, `product-address.txt`, `r8-model-check.txt` and
`r8-suites.txt` with `r8-result.txt`.
`~/kajo-scratch/native-tier-compile/record/`: this record and its
script (`105.md`, `record105.py`).
