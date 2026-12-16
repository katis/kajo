# 120. Inlined sends, part 4: allocation in compiled code

Date: 2026-12-16. Built by a build agent from 45d468b (the brief:
`docs/modules/inlined-sends.md`, "Part 4: allocation in compiled code"; as
built: "Part 4 as built" there), verified by the main session while the
owner was away ("The main session's check of part 4" there). The agent's
commits: 8694d42 to 800db11; the final code commit is 9b52647.

## What is not met, first

- **The gain is small over what the part began from.** Over the new code
  with its switches off the default takes 2.3 percent less wall clock and
  1.0 percent less CPU on the kernel's tests (eighteen launches an arm);
  over the start's binary it is 1.7 and 0.2 percent, and on the
  development tests 1.0 and 1.1. The new code with everything off reads
  0.8 percent more CPU than the start on the kernel's tests, inside the
  rule's bound, cause not established.
- **The first closure form ran a freed block method.** It wrote the block
  method's oop into the compiled code; the method's hash does not cover a
  block literal, so a method recompiled from the same source into a reused
  entry matched the old code. The part's suites, its random programs and
  the rule's first block passed over it; `native-jit` hung on it in the
  first tier run. Fixed in 99306a3: the form reads the block method from
  the frame's method at every closure. The main session listed every other
  literal the lowering folds: none has the fault.
- **The core tier ran four times.** The first was stopped by the fault
  above; the second died when the agent's login expired (the tier was its
  child); the third read `failed=1` on `new-check`, one warning in a
  by-hand counter that only Xcode's optimizing build of the frameworks
  gives; the fourth, on 9b52647, `failed=0` in 11 290 s
  (`~/kajo-scratch/inlining/v4/check-2/gates.log`).
- **The rule ran twice and the default changed.** The first block named
  the blocks compiled with their method too; the code then changed, the
  second block read a near tie and its pooled second half named the
  default without them. The clause that decided was made looser by the
  pooling (the main session's rule: a bound from the launches' range,
  which grows with their number). The blocks are ahead by 1.3 to 2.6
  percent of the kernel tests' wall clock in every block of parts 3 and 4.
- **Not built, by the brief's clauses**: an Array literal's allocation
  (`push_new_array`, at most 0.48 percent of the kernel's tests),
  `basicNew:` of byte classes (0.08), a closure whose home needs a Context
  (1.5 percent by the table, not in the brief).
- **`basicNew:` on a String is 6 to 7 percent slower** in its micro
  kernel: the primitive's activation saves two registers on every call
  now, the calls the form cannot answer too.
- **Narrower than the brief's Tests list**, all said by the agent: the
  edges of the nursery are set from the test and not by filling it; the
  refusals of `primBasicNew` have no test of their own through the form;
  the random programs assert closures made in compiled code and nothing
  for `basicNew`; the `fastLimit` variant runs by the word the stress flag
  sets, not under the flag; three of the broken variants fail the part's
  own comparison and not the heap verifier; steps 2 to 4 are one commit.
- **The forms at an inlined site were priced by arithmetic** (at most 1.6
  percent of the kernel's tests), not by a scratch build as asked.
- **One number of the hand-back does not hold**: "compiled code still
  calls the VM about 6.7 million times". Its own tally says 11.1 million
  (16.5 with the part's switches off).
- Rows past the A/B's control by the letter in the agent's own A/B:
  interpreted `arith` and `st-closures` 1.008; under the JIT `ivars` 1.025
  (0.9 percent more instructions, not read) and `storeheavy` 1.017. The
  tier's A/B reads 0.997 to 1.005 at 1 worker.
- No app row and no device row of the new default (iOS runs no code made
  at run time).

## What was built

- **The allocation itself** (`F::alloc_young` in `lower/src/lib.rs`): the
  VM's young allocation restated for compiled code. Three tests on the
  worker's own nursery words; then, with no call and no poll between, the
  nursery's top, the next entry, the body, the header and last the
  entry's state word. Any test that fails is the VM's call as before.
- **Closures of blocks that need no home** (`LOWER_ALLOC_FORMS`,
  `KAJO_JIT_ALLOC_FORMS`). Each value that goes in is tested first with
  the barrier's own test; one that would need barrier work leaves for the
  VM.
- **`basicNew` and `basicNew:` of pointer classes** (`LOWER_ALLOC_PRIMS`,
  `KAJO_JIT_ALLOC_PRIMS`), in the primitive's activation, with
  `primBasicNew`'s checks in its order.
- **Step 0**: the store table is made with every flag of the compile
  thread and knows an allocation's stores and their order; `class_of`
  across an index taken again by another class; a ByteArray held
  relocating under the forms.
- **Step 1**: a count of the allocations by kind. Over half of the
  closures (3.5 of 6.4 million on the kernel's tests) need no home; no
  value young in another nursery was ever met on one worker.
- Interface version 9, facts version 7.

## Measured

The rule's second block and its second half pooled (18 launches an arm,
medians, on 99306a3), each over the start's binary and over the twins
(the new code, its switches off):

| arm | K wall | K CPU | T wall | T CPU |
|---|---:|---:|---:|---:|
| closures, over the start | 0.988 | 1.002 | 0.991 | 0.990 |
| and `basicNew` (the default), over the start | 0.983 | 0.998 | 0.990 | 0.989 |
| and the blocks, over the start | 0.967 | 0.988 | 0.986 | 0.983 |
| the twins, over the start | 1.006 | 1.008 | 0.998 | 0.998 |
| the default, over the twins | 0.977 | 0.990 | | |
| and the blocks, over the twins | 0.962 | 0.981 | | |

K is the kernel's 268 tests, T the development image's tests. Micro
kernels: a closure takes about half the time it took, `basicNew` 0.66,
`basicNew:` of an Array 0.67. The benchmark `alloc` under the hot JIT
takes 0.71 of its time. A run of K makes 3.7 million closures and 1.95
million objects in compiled code, and its calls into the VM fall from
16.5 million to 11.1.

## The main session's check

Under a rule written before the agent started
(`~/kajo-scratch/inlining/v4/verify/rule.txt`).

- The allocation read beside the VM's, test for test and store for store;
  the closure's value test beside the insertion barrier; `basicNew`'s
  checks beside the primitive's; every writer of the words it touches
  found again by a grep of its own. No fault found.
- `just model-check` 98 tests; the part's suites and their neighbours in
  a debug build, 84 tests; the lowering's 35; `check-tier-test` 281
  checks; the kernel's 272 tests under `--jit hot` and under `--jit all`,
  each with every verifier on (`verifies=2152`).
- The faulty first form, built again from 8780f9f and run under the new
  test: it fails (it answers the old block's value where the new one is
  right), on the head it passes.
- The disassembly diff, 45d468b against 9b52647: 430 functions compared,
  426 the same, `interpret` among them; the other four are the three
  counted wrappers and the worker's initializer.
- Three launches an arm on the kernel's tests with the head's own build:
  the default with nothing set reads 0.977 of the start's wall clock and
  0.989 of its CPU; with the blocks 0.959 and 0.987; the switches off
  1.002 and 1.000. The CPU gain is larger here than in the rule's blocks
  (0.998); three launches do not settle which.
- The prices again: a closure 395 instructions and 57 cycles before, 97
  and 15 now; `basicNew` 446 and 62 before, 228 and 31 now.
- The rule's three blocks read by a reader of its own: the agent's numbers
  to four digits.
- The tier from its files: every gate `leftover=0`; one THIN margin, in a
  marking test this part does not touch (2.4 of 3 s, read once); the much
  shorter release gate is a warm build; the Mac matrix and the iPhone
  matrix 159 rows each, no failed launch and no fallback, frames missed
  only in the oracle's ring rows (8 and 3) and the control that misses
  nearly every frame by design.

## Decided by the main session (the owner may reverse each)

1. The default is the one the rule names: closures and `basicNew` on, the
   blocks off.
2. The blocks are turned on with the next change to the core, as a
   decision and not as the rule's verdict: they are ahead in all five
   blocks of two parts. One confirming block first, with a bound that is
   a fixed number.
3. The JIT's series stops here. What is left costs more than it can give
   back on the rows there are; the next lever is read on a longer, real
   program first.
4. The refusals of `basicNew` through the form get their test in the next
   core change.
5. Next is calling C functions through libffi (`docs/modules/ffi.md`).

## For the owner

Nothing blocks. Whether the JIT's series should go on before the C calls
(recommended: no).

## Not verified

- The agent's sanitizer, Linux and seeded runs by hand (read, not
  repeated); the development tests by launches of the main session's own.
- Why the new code with its switches off costs 0.8 percent of the CPU;
  `ivars`' extra instructions.
- The new default in an app or over a long session.
