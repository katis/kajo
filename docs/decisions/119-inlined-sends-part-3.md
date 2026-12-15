# 119. Inlined sends, part 3: the VM's calls from compiled code

Date: 2026-12-15. Built by a build agent from 61b21e9 (the brief:
`docs/modules/inlined-sends.md`, "Part 3: the VM's calls from compiled
code"; as built: "Part 3 as built" there), verified by the main session
while the owner was away ("The main session's check of part 3" there).
The agent's commits: 0651508 to 409ea0b; the final code commit is 6885bbd.

## What is not met, first

- **The core tier read `failed=1`** in 10 125 s on 2022328 (code 6885bbd;
  `~/kajo-scratch/inlining/v3/check/gates.log`) and was not run again. The
  one failure is `matrix-iphone` at its build, 66 s: Xcode 27.3's device
  components are still not installed (decision 118; the owner's). Xcode
  was 27.3 (27C47) at the run's start and end, which `gates.log` now says.
  The iPhone matrix is not measured; nothing of this part runs on an
  iPhone.
- **The rule ran twice and the defaults changed twice.** The first block
  (on 883311d) named all three switches and febf057 turned them on. Then
  `just ios-check`, with Xcode's compiler, asked for two `unsafe` markers
  that PATH's toolchain had passed (760bf9c): code changed after the
  block, so by the rule the block ran again, on 760bf9c, and named the
  first two; 6885bbd turned the blocks off again. The typecheck should
  have come before the block.
- **A method's blocks compiled with it are built and off by default.**
  They gain 1.3 to 2.1 percent of the kernel tests' wall clock in the two
  blocks and are lower than the forms alone in all eight quantities of
  both; the rule prefers the fewest switches within its bound (0.015),
  and the two blocks read 1.021 (outside) and 1.013 (inside). The clause
  moved, not the gain.
- **Two items of the brief's Tests list were built narrower and not
  said** (the main session's reading): `class_of` is tested across a
  class table grown by a thousand classes in a stop, not across a class
  defined and removed; the store table under the JIT's flags is made with
  none of this part's flags, and no method in it has a primitive form.
- **The random programs reach no primitive form and no `class_of`** (they
  send none of the seven primitives and no `class`); the forms are
  reached by their own suites only.
- **No byte object is held relocating under a form** (an Array is, read
  through the `slotAt:` form). **`class_of` has no broken variant**; its
  tests would fail on the start only by the form's counter.
- **Not built, each by the brief's clause**: `k_special_send`'s frame
  (the split removed both frames and the micro kernel ran 0.9995 of the
  instructions, the bar 0.98); the forms at an inlined site; primitive
  118.
- **The hot pc after `push_closure` and `push_new_array` buys nothing
  measurable** on the two test rows (10.9 instructions an iteration of
  the closure kernel, no time) for 2.3 and 1.6 percent more compiled
  code. Kept with the exec forms: the next part's closures go on in it.
- **`kajo aot`'s objects are not the start's byte for byte**, as the
  brief's bar asked beside a version change (the brief was the main
  session's): the interface and facts versions moved twice (6 to 8, 4 to
  6), and with them the layout hash and every method hash. A scratch
  build with only the versions and the fourteen new constants put back
  writes the start's objects byte for byte in the three configurations.
- **One row of the agent's interpreted A/B is past its control by the
  letter** (`st-closures` at 1 worker, 1.006 against 1.005); the tier's
  own A/B reads it 1.008 at equal instructions. The main loop moved from
  0 to 32 mod 64; `interpret` is the same instruction for instruction.
- **Step 1's ceilings are against an estimated whole** (the worker's CPU
  at 3.1 GHz), and one does not reproduce: the hot pc's "under 2.7
  percent" is 4.6 by the table's own price (8.28 million calls at 57.6
  cycles). No decision rests on it.
- **The model lets the added block die only before it is bound.**
- Smaller: the kept record of the tier's tools was written after the
  tier, not at its start; `scripts/lower-build.sh test` and `just
  model-check` by hand ran on febf057 (the tier ran both on the final
  code); a doc comment in `Workers/Worker.swift` now sits above the wrong
  struct; no app row and no device.

## What was built

With everything of part 2b on, compiled code called the VM 33.3 million
times a run of the kernel's 268 tests. This part answers the commonest of
those calls in compiled code.

- **Step 0.** The thin random suite's event is held by a forcing test
  (`DependencyTests.aDependencyThatDiesInAnAllocationsCollectionUnbindsTheGroup`,
  with its broken case) and `collectEveryAllocation` is out of the seed
  chase (5 of 300 seeds unbound a group). `gates.log` names the Xcode a
  run and each Xcode gate ran on, and says a change. A test reads a store
  table of code lowered with the JIT's flags of parts 1b and 2 (12 heap
  stores against 8, each a `stlr`; the broken twin
  `LOWER_BROKEN_FORM_PLAIN_STORE` names 4).
- **Step 1, the prices** (cycles a call under the hot JIT): `byteAt:`
  67.7, `slotAt:` 48.6, `scalarAt:` 63.4, `class` 34.0, a closure made
  57.6, `basicNew` 62.5, a `value` on a block with no code 161. Each
  costs more under the hot JIT than interpreted.
- **Step 2, primitive forms** (`LOWER_PRIM_FORMS`, `KAJO_JIT_PRIM_FORMS`).
  The activation of a method whose primitive is 132 `byteAt:`, 117
  `slotAt:`, 133 `byteSize`, 54 `bitAnd:`, 19 `identityHash`, 124
  `scalarAt:` or 136 `scalarSizeAt:` makes the primitive's own checks,
  answers and goes on at the caller's resume point; any check that does
  not hold is one tail call of `k_prim` as before. `slotAt:` leaves for
  the VM while the barrier word is not 0. A counter a form in the
  worker's new last field (`Worker.part3`).
- **Step 3, exec forms** (`LOWER_EXEC_FORMS`, `KAJO_JIT_EXEC_FORMS`).
  `class_of` reads the class table in compiled code: its seven writers
  each run before the VM, after it or in a stop, so three loads with no
  poll between them and no new word of the worker. The pc after
  `push_closure` and `push_new_array` is a hot pc.
- **Step 4, blocks with their method** (`NativeJitConfig.blocksWithMethod`,
  `KAJO_JIT_BLOCKS`). The compile thread adds the block methods of a
  method's literal frame, and theirs, to the method's batch, each with a
  slot of the requests' weak list; the model first (`blockAdded`, the
  rule `addedHasSlot`).
- Interface version 8, facts version 6. 2120 lines in 30 files.

## Measured

The rule's second block (`rule/read2.txt`, 810 launches on 760bf9c; the
ratio of each arm's median to the twins', which have the three switches
off):

| arm | K wall | K CPU | T wall | T CPU |
|---|---:|---:|---:|---:|
| the primitive forms | 0.934 | 0.944 | 0.968 | 0.935 |
| and the exec forms (the default) | 0.928 | 0.947 | 0.961 | 0.931 |
| and the blocks | 0.916 | 0.941 | 0.958 | 0.925 |

K is the kernel's 268 tests, T the development image's tests. The three
control rows read 0.998 to 1.002; the twins against the start at most
1.0075; every launch right. The first block read 0.940, 0.928 and 0.909
on K's wall clock.

Calls from compiled code into the VM on K: 33.7 million before, 19.6
with the primitive forms, 16.4 with the exec forms too. The forms answer
13.9 million primitive calls and 3.0 million `class_of` a run. With the
blocks 80 are added on K and the `value`s that end interpreted fall from
657 000 to 486 000.

## The main session's check

Under a rule written before the agent started
(`~/kajo-scratch/inlining/v3/verify/rule.txt`).

- Each form read beside the VM's primitive (`Strings.swift`,
  `KernelPrimitives.swift`, `Primitives.swift`, the object memory's
  accessors): every case a form answers is a case the primitive answers
  the same; the body comes from the state word loaded for the read; the
  way on is `k_prim`'s own. No fault found.
- The class table's writers found again by the main session's own grep:
  the agent's seven, each before the VM, after it or in a stop.
- Two things suspected in the added blocks' code and then read away: the
  header the compile thread reads is in the entry table, and the
  publication makes the republication wait for every member.
- `just model-check` 98 tests; the new and changed suites in a debug
  build 35 tests in 6 suites; `slotAt:` with no upper bound by hand traps
  at `KajoVM/ObjectMemory.swift:241`; the lowering's tests 34 of 34;
  `check-tier-test` 280 checks.
- The disassembly diff, 61b21e9 against 6885bbd: 430 functions compared,
  429 the same, `interpret` among them (1543 lines); the one that differs
  is the worker's initializer, for the new last field.
- The rule's hash is the one noted before the agent started. A reader of
  the main session's own gives both blocks' verdicts as the agent's (all
  three pass in both; the first names the three, the second the first
  two), with no clause near.
- Two launches an arm on K with the head's binary: the default with
  nothing set reads `jitPrimForms=1 jitExecForms=1 jitBlocks=0`, 0.915 of
  the twins' wall clock and 0.939 of their CPU, and 0.930 and 0.949 of
  the start's; the twins against the start 1.016 and 1.010 (two launches;
  the block's eighteen read 1.0055 and 1.0007).
- One price repeated: `byteAt:` 452.4 and 453.3 instructions an
  iteration over the base (the agent's 453.0).
- The tier from its files: every gate `leftover=0`, no THIN and no PAST
  margin, the two much shorter gates warm builds, 741 + 252 + 43 + 14 + 2
  tests, the Mac matrix 12 frames missed in 3 oracle ring rows and no
  fallback.

## Decided by the main session (the owner may reverse each)

1. Recorded with the tier as it read; the iPhone matrix is not run alone
   afterwards.
2. The default is what the rule's deciding block names: the primitive
   forms and the exec forms on, the blocks off. The blocks are read again
   after the next part, when compiled code makes closures.
3. The hot pcs stay, for the next part.
4. Next is allocation in compiled code (a closure 7.0 million calls a run
   of K, an Array 1.2, `basicNew` and `basicNew:` 2.0; by step 1's prices
   about 5 to 6 percent of K at most). Its step 0: the store table made
   with every flag of the compile thread and a method with a primitive
   form in it; `class_of` across a class removed; a byte object held
   relocating under a form; the forms at an inlined site priced (about 2
   percent of K at most); the displaced comment.
5. The foreign-function interface follows that part, whatever the part
   leaves.

## For the owner

- Xcode 27.3's device components still need installing (opening Xcode
  once offers it). Until then the iPhone and iPad gates fail at their
  build.
- Not blocking: whether the blocks should be on by default now (the
  first block of the rule said yes, the second no; recommended: not
  yet), and whether the FFI should come before the allocation part
  (recommended: after it).

## Not verified

- The agent's sanitizer, release, Linux and seeded runs by hand (read,
  not repeated).
- The development tests by the main session's own launches (K only).
- Why the two blocks differ on the blocks' gain by 0.8 percent of K's
  wall clock.
- The new default in an app or over a long session; what Xcode 27.3
  changes for the apps.
