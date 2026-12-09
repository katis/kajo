# Release with Cranelift, part 5: the default flips and the C generator is removed

The owner's decision of 2026-12-08 (decision 82's answer: "just remove
the old code generator"; "Remove anyway"). Built 2026-12-08 by a build
agent from `docs/modules/cranelift-release-part-5.md`, whose "As built"
section holds the tables; verified by the main session from its files.
Starting commit 2f8d8dc, the flip 0124a98, final code commit 52760e5.
The core tier ran on 52760e5: `failed=0`, 22 gates with
`check-tier-test`, 8745 s
(`~/kajo-scratch/cranelift-part-5/check/gates.log`; part 4's took
10 095 s). The rule's copy is timed 17:01:12, before step 1's first file
(17:02:35); the choice (5db801b) is committed before the flip.

Since this part the lowering over Cranelift (`lower/`) is the one
producer of native code. `Sources/KajoAOT/Generator.swift` is gone, and
with it `kajo aot --producer`, the C generator's ten options, the tests'
clang compile of generated C and its disk cache, two of five
configurations of each native gate and the shells' `native=c`. No C
compiler runs over generated code anywhere; clang remains as the linker's
driver.

## What was lost and is not replaced, said first

- **A sanitizer's view of generated code.** Under ThreadSanitizer the
  tests compiled the generated C with `-fsanitize=thread`. Cranelift's
  code is not instrumented; the VM's slow paths it calls still are. The
  sanitizer reported nothing there in any recorded run. Nothing replaces
  it.
- **A second implementation.** The oracle compared the lowering's native
  sends with the C producer's on every run. `scripts/native-sends.txt`
  holds the counts both agreed on at 2f8d8dc. It says that a count moved,
  never which side is right. The interpreter stays the oracle for
  answers.
- **The C compiler's warnings** over generated code (`-Wall -Wextra
  -Werror`). Cranelift's verifier on every function stands there.
- The C generator's levers, the by-hand broken variant that edited the
  generated C's activation, and the tests' disk cache of native modules.

## Not met and not verified

- **The bar's grep reads 9, not 0.** All nine lines are the refusal this
  part adds, `kajo aot`'s help line and the tests of them. The brief
  asked for no file naming the C producer and for a refusal that names
  it; the two cannot both hold. The main session repeated the grep: the
  same nine lines.
- **The code comparison names 15 functions, not 14.** The doc and the
  hand-back say 14; `step7/step7-code-compare-2.txt` lists 15 outside
  `KajoAOT` and the `kajo` command: `NativeLayout.constants` (the real
  change), twelve standard-library specializations, one outlined copy of
  `NativeMethodInfo` and the `[Character]` witness accessor, all
  reshaped by the removal. No function of the interpreter, the collectors
  or the native runtime is among them.
- **The distributed `kajo`'s size before is part 4's**, 7 697 616 bytes
  at other paths, against 7 578 504 now. No dmg was built. The package's
  release `kajo` went from 3 890 312 to 3 762 216 bytes, both built from
  scratch trees at paths of equal length.
- **The fuzz run with `KAJO_FUZZ_AOT=1` mutated nothing.** Its 60 s went
  to the corpus: 45 738 inputs lowered at 557 a second in 82 s, then
  done. Every corpus image was lowered once; no new input was.
- **The Linux gate's plain VM piece printed `findings_skipped=0`**, 1 in
  the loaded piece and by hand. Its log holds no line of the one finding
  (`aTurnOverrunsItsBudgetByAtMostAFifthOfAMillisecond`), neither
  skipped nor run, while the run still counts 536 tests. This is decision
  82's open item (that log lacks lines) again; the cause is not known.
- The conflict half of the inline store is reached by one test that
  holds the object in its relocating state by the VM's step functions.
  No stress run reaches it: 19.2 million native stores under relocation
  at every cycle gave 0 conflicts, interpreted too.
- The store table's check reads a Mach-O disassembly; on Linux its test
  is a row of `linuxRows` and the ELF object is not checked.
- The iPhone's oracle ring rows missed 1, 5 and 36 frames of 1200, the
  last behind a 21.13 ms scavenge stop, the phone at "serious" for 131 of
  274 readings. Part 4's matrices read 1 to 6; part 2's read 32 once. No
  VM code changed here but one layout constant. The Mac's same rows
  missed 7, 7 and 10 (4 to 5 in part 4). One iPhone `mainload` row under
  `young=stw` missed 1 frame, the third matrix in a row.

## Step 1 and the choice

Tables: `~/kajo-scratch/cranelift-part-5/step1/tables.md`.

- **The counts.** Five runs of each of five configurations at 1 worker:
  all 60 rows gave one number, each lowering configuration equal to the C
  configuration it stood against on all twelve kernels, and Linux equal
  to the Mac on its ten. So the fixture holds all twelve kernels in all
  three lowering configurations (36 lines).
- **The store table.** 62 848 stores in the kernel image's product
  object: 369 to the machine stack, 45 654 to the Process's frame,
  15 933 to the worker, 892 to the heap, each of those a `stlr`, 0
  without a row. Made and read in 6.8 s of the clause's 60. The full form
  was chosen.
- **The conflict half.** Stress did not force it; the relocation tests'
  step functions do. No product switch was added.
- **Two starting positions were wrong.** `brokenNoSendCount` and
  `brokenNoFlushAtPoll` are not the C generator's alone: the lowering
  implements both and they stay.

## What was built

- **The fixture** (5db801b, the C producer still compared):
  `native-golden` fails a kernel whose native sends differ from
  `scripts/native-sends.txt` or that has no line; the Linux gate's
  `golden` piece reads the same file. Planted run: `fib FAIL the fixture:
  native sends 79875841, the fixture's lowered-subset fib has 79875842`
  and `walk FAIL the fixture: no line for lowered-subset walk`, rc 1.
- **The flip** (0124a98, the C generator still in the tree): `kajo aot`
  lowers by default. On that commit by hand: the three native gates rc 0
  in all five configurations with the oracle, and the native suites, 47
  tests, plain and under the sanitizer.
- **The move** (c9bb461): `AOTOptions` to `Sources/KajoAOT/Options.swift`
  unchanged.
- **The removal** (3f961c4): 1050 lines of `Generator.swift`,
  `NativeProducer`, the tests' compile path and cache, nine tests (each
  with its row in step 1's table: three have a twin on the lowering, one
  was the generator's own, four were the cache's, one became a
  duplicate). `kajo aot` refuses `--producer` and the ten old options,
  exit 2, with a line that names a new `kajo new` and `KAJO_NATIVE=NO`.
  A script from before part 4 run against the new `kajo` ends in that
  line and its own.
- **The store table** (5d2f77b): each store the lowering builds carries
  a source location naming its purpose; `kajo aot --store-table` writes a
  row per store range, and `native-cc` fails on a store with no row and
  on a heap store that is not a `stlr`
  (`scripts/store-check.awk`). The object with the table on is the object
  without it, byte for byte. Broken variant, in a test: `FAIL heap store
  not a stlr: kn_R19_0+84 ... str x6, [x1, #0x10]`, `plainheap=8`.
- **The conflict test**: `x=7 y=8 nativeStoreConflicts=1 storesRedone=1`;
  with the post-store check left out `x=20 y=@1 nativeStoreConflicts=0`.
- **`W_NFLOATS`** (52760e5) is a layout constant, so the layout hash
  covers it and every module made before is refused at bind
  (`nativeRefused=its_layout_hash_is_not_this_VM's_build`).

## The tier

`failed=0` in 8745 s on 52760e5, every gate `leftover=0`. Against part
4's: `swift-test-load` 473 s (727), `native-golden` 184 s (341),
`native-kernel-test` 97 s (187), `native-cc` 139 s (130), `linux` 886 s
(1638, its tests compiled C in the container before), `tsan-load` 2844 s
(2906), `arc-check` 6 s (62: it reused the build of the by-hand run on
the same commit; `names: 162 of 162 found`). 537 VM tests (543, less nine,
plus three) and 221 in the compiler bundle and its tools phase, 0
sanitizer reports. The aligned A/B against 2f8d8dc: 0.991 to 1.007 at
one worker with instructions at 1.000, 0.972 to 1.042 at eight with
instructions 0.996 to 1.001. Both matrices: 159 rows, 0 fallbacks. No
margin THIN.

## Verified by the main session

- The tree clean at 759135d, seven commits, no process and no container
  left, `AGENTS.md` and `docs/PLAN.md` untouched, `lower/Cargo.toml` and
  `Cargo.lock` unchanged.
- `rule.txt` is the brief's section byte for byte.
- The gate log, the flip commit's outputs, the planted run, the
  refusals, the store table's lines, the sizes and the matrices' tables,
  each read in its file.
- **Each remaining option still changes something**, which the hand-back
  did not show (`verify/levers.txt`): on four kernels and one Smalltalk
  image every one of `--no-float-path`, `--no-hot-special`,
  `--no-fuse-compare`, `--no-split-store-check`, `--no-cold-send-helper`,
  `--full` and `--subset loops` gives another object on at least one, and
  `--store-table` gives the same object and a `.stores` file.
- **The shells' refusal of `native=c`, launched once**
  (`verify/shell-native-c-files/last.out`): the Mac shell the tier built
  printed `native=refused native=c: native=1 binds
  arith.kasm.native.dylib` and ran the kernel interpreted, `ok=1`.
- One by-hand probe of the agent (`step7-fuzz-nolib.txt`, one input)
  ran 51 s into the tier, during `clean-build`. No measuring gate was
  running.
- `.build/native-test-cache` (285 MB, 1379 dylibs nothing reads any
  more) was removed by the main session.
- In ADR 0015's note "against no clause" was reworded.

## Decided by the build agent, reversible

- The fixture lives at `scripts/native-sends.txt`, not beside the
  kernels, so that a change of it alone owes `native-golden`.
- The C-only fields of `AOTOptions` left in the removal's commit, not in
  the move's, which must not change what `kajo aot` accepts.
- `kajo aot`'s line no longer has `producer=`.
- `KAJO_FUZZ_AOT=1` with no lowering library stops the fuzzer at once.
- The store table's broken variant is a test, not a switch of
  `native-cc`.
- The float sweep compares the interpreter with the lowering with and
  without its float path.

The brief's six questions were built as recommended and the owner may
reverse each: the fixture in place of the oracle; the store table in its
full form; a refusal that names the fix for a project generated between
AOT 2 and part 4; `--producer` gone entirely; the gates and the
configurations keep their names; the tests' disk cache gone.

## Open questions

1. Is the fixture of native sends enough in place of the oracle?
   Recommended: yes. It says a count moved; the interpreter stays the
   oracle for answers.
2. May the refusal's own lines name the C generator and `--producer`,
   so that the bar's grep reads 9? Recommended: yes. The refusal is what
   an old project meets, and a line that does not name what is gone
   helps nobody.
3. Is an ELF form of the store check built for the Linux gate?
   Recommended: not now. The Linux object is lowered by the same code,
   and the Mac's two targets are checked in every `native-cc`.

## The owner's answers (2026-12-08)

To the three questions, put together with the native tier's four and
each with its recommendation: "accept all". The fixture of native sends
is enough in place of the oracle. The refusal's own lines may name the C
generator and `--producer`, so the bar's grep reads 9. An ELF form of
the store check for the Linux gate is not built now. Recorded with the
native tier's part 2 (decision 87), because a build agent's unverified
commits sat on master when the answer came.
