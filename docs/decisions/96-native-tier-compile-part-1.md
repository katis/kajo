# 96. The native tier, compiling in the process, part 1: measurements

2026-12-10. Part 1 of `docs/modules/native-tier-compile.md`, measured by a
build agent at 44796ea and verified by the main session while the owner
was away, from the raw files and with runs of its own. Nothing of the
product changed: the agent's one commit (a20fafb) is the brief's sections
"Part 1 as measured" and "Parts 2 to 4 as revised after part 1". No tier
(`just check --dry-run`: docs only). Every number is from a scratch clone
of 44796ea with uncommitted patches, kept in
`~/kajo-scratch/native-tier-compile/part1/patches/`.

The question of the part: a development image starts interpreted and a
thread of `kajo` compiles methods while it runs. Does the machinery hold,
and which methods should be compiled when?

## Not met, said first

- **No compiling policy pays back on the rows the brief has.** The
  kernel's tests run 5 s and the development tests 0.5 s. Lowering every
  method of the kernel image costs 3.4 to 3.7 s of CPU, and native code
  saves at most 1.8 s of those 5 s (every method bound at start reads
  0.653 of interpreted). So nothing that compiles everything can gain in
  CPU there, whatever the order. By the agent's rule, which asks for a
  gain in wall clock and in the process's cycles, no policy wins.
- **The agent's wall-clock bounds are of a vehicle slower than the
  compile it stands for** (found by the main session). The late arms
  were to publish one group every 1.01 ms, the measured cost of lowering
  a method. The gap is a sleep after each publication, and the sleep
  overshoots: the arms published one group every 1.67 to 1.77 ms, and
  "every method in the background" ended its run with 3053 of 3554
  bound. The real compile thread beside it lowered a method every
  1.05 ms. At that rate (the main session's run) the same arm reads 0.831
  of interpreted in wall clock where the agent's read 0.966, and the
  sample arm 0.782 where the agent's read 0.830. With the compile CPU
  added they read 1.54 and 1.07 in cycles, so the verdict stands.
- **No well-formed hot policy was measured.** The sample arm's set comes
  from a sampler in the poll's slow path, where a method with no send
  and no back jump is never the current method, and its "with what it
  sends" does not follow special sends. Decision 93 found that special
  sends of `=`, `size` and `at:` make nine tenths of the crossings. The
  arm makes 20.9 to 25.7 million crossings each way.
- **The interpreter's entry was read where it cannot gain.** Item 5 read
  it with every method bound (768 activations to enter) and under the
  slow background arm (the entered methods' callees unbound), and
  reports "no gain". It was not read in the configuration that ships,
  the product's subset bound at start, where decision 94 measured the
  cheat. The main session's run: the product form of the check (form B)
  reads 0.934 of the same binary with the entry off on the kernel's
  tests and 0.854 on the development tests (cycles 0.936 and 0.839).
- **The entry's cost on the interpreter is not established.** The agent
  read it between two aligned builds: `sends` 1.308 and `fib` 0.887 for
  form B, `storeheavy` 0.884 and `ivars` 1.047 for form A. With no
  module bound those builds run 1.03 to 1.47 of the base's instructions
  at 0.81 to 1.31 of its cycles (the main session's reading of the same
  rows). An arithmetic kernel that makes one send does not run 47
  percent more instructions because of a check at a send. The rows show
  that each form moved the loop's code. They do not show what a check
  costs.
- **The late arms fail one kernel test**, 5 launches of 5:
  `KnownFaultsTest>>testARetiredSourceGoesWithItsMethod`. The agent's
  reading: a request made at an install holds its method by a pending
  root until the publisher reaches it. Read, not forced. The policies
  were read on the other 267 tests, by an addendum written before the
  run.
- Not done of the brief's part 1: the twelve kernels under the policies;
  activations by engine (crossings and sends by engine stand in); the
  entry beside a wider subset; anything at 8 workers in items 2 to 6;
  the compile thread under load.
- The main session's check read the policies on the kernel's tests only,
  three launches an arm, and chose its gap from more probes than its rule
  allowed (the first probe was a cold launch).
- The Mac was not silent: `mediaanalysisd` and `corespotlightd` at 1.3 to
  1.8 cores at times, in the agent's runs and at the start of the main
  session's.
- Small things the doc says more firmly than its files: a participation
  that reads one method held "at most 0.34 ms" (1.6 ms in the first
  pass); the hardened copy's refusal exits 0; the Linux times are one
  launch each, and `closures` compiled into memory read 2212 ms against
  1811 ms from the object file there (`fib` the other way).

## What was measured

The machinery (the brief's starting positions 1 to 5 and 8 to 10 held):

| item | reading |
|---|---|
| Code into memory | `lower/` with `cranelift-jit` 0.138.1 (21 more packages, all from the cache) and one region mapped for JIT use. Twelve kernels in two configurations: checksums and sends the interpreter's, native sends the fixture's on 24 rows of 24, instructions 0.9993 to 1.0003 of the object file's. The kernel's 271 and the development image's 366 tests pass. |
| One mapping | The first pass lost 18 of 96 launches to a data region placed more than an `adrp` away; code and data now share one mapping. |
| A batch | Its fixed part is 12 or 13 shared functions, 2.8 to 3.1 KB and 1.1 to 1.4 ms. A method costs 1.80 ms alone, 0.97 ms in a batch of 100 and 0.96 ms in one batch of everything. Cranelift's verifier is 39 percent of the time. |
| Facts from a running heap | A reader on the publisher's thread matched the image file's facts for all 3554 methods in 8 passes of 8 while the tests ran. 10 to 12 µs a method; 64 methods in one participation held it up to 2.6 ms. |
| The verifier's place | At every stop: 7587 runs, 1.27 s, the run 6.15 s. Only after a publication, an unbind or a reuse: about 1150 runs, 0.21 s, 5.25 s. Off: 5.09 s. |
| Units at run time | Eighteen sites assume the units are known at the bind. The model gains one step: a unit's code memory given out again, apart from its range of the resume table. |
| Code memory | A write-access toggle pair costs 37 to 53 ns. A second thread writing code leaves a running worker's cycles at 0.990 to 1.004. A `kajo` signed ad hoc with the hardened runtime and no entitlement is refused the region with one line. |
| Linux | Three kernels compiled into memory in the gate's container with stock memory: checksums, sends and native sends right. |
| Signing | The repository's `kajo` and the checkout's are not hardened, so the tier runs there. The dmg's `kajo` is hardened with no entitlement, so it would be refused. |

The policies on the kernel's 267 tests (wall clock and cycles over
interpreted; the agent's five launches an arm, then the main session's
three at the compile thread's rate):

| arm | wall | cycles | cycles with compile CPU | crossings out |
|---|--:|--:|--:|--:|
| Every method bound at start, no compile (control) | 0.653 | 0.644 | | 798 |
| The product's subset bound at start, no compile | 0.812 | 0.807 | | 1.66 M |
| Every method compiled at start | 1.335 | 1.340 | | 798 |
| Every method late, one every 1.67 ms (the agent's) | 0.966 | 0.967 | 1.57 | 14.9 M |
| The same with a real compile thread beside | 0.987 | 1.698 | | 14.8 M |
| Every method late, one every 1.05 ms (main session) | 0.831 | 0.828 | 1.54 | 7.1 M |
| The sample with what it sends, every 1.67 ms (the agent's) | 0.830 | 0.827 | 1.12 | 25.7 M |
| The same every 1.05 ms (main session) | 0.782 | 0.778 | 1.07 | 20.9 M |
| The product's subset late, every 1.05 ms (main session) | 0.854 | 0.850 | 1.17 | 4.5 M |
| The same, sampled methods first (main session) | 0.845 | 0.840 | 1.16 | 5.9 M |

On the development tests (0.5 s) the agent's rows: bound at start 0.686,
the subset 0.922, compiled at start 11.3, late with a compile thread
1.51 in wall clock and 2.5 in cycles.

The interpreter's entry, form B, entry on over entry off in one binary:

| bound | kernel's tests, wall and cycles | development tests |
|---|--:|--:|
| Every method at start (the agent's) | 0.997, 0.997 | 1.000, 1.005 |
| Every method late, slowly (the agent's) | 0.998, 0.998 | 1.057, 1.046 |
| The product's subset at start (main session) | 0.934, 0.936 | 0.854, 0.839 |

## The main session's check

- The commit is one doc file. The tree is clean, nothing is pushed, no
  process or container was left, and the agent met no prompt.
- The agent's rule is from 08:16:44, after its controls (08:15:50) and 8
  seconds before the first run it governs; the original text is kept
  beside its addendum.
- Item 4's table recomputed from the raw rows with a reader of its own:
  every ratio the same, no failed launch, no zero in a work counter.
- The patch applies to a fresh clone of 44796ea and builds offline. The
  rebuilt images give the agent's facts byte for byte.
- A rule written first (`verify/rule.txt`, 09:09:13, two addenda before
  any number). Reproduced: 0.650, 0.812, 0.966 and 0.831 where the agent
  has 0.653, 0.812, 0.966 and 0.830, and one publication every 1.67 ms.
  The other arms are in the tables above.

## Decided by the main session (the owner may reverse each)

1. The lowering takes `cranelift-jit` and stays one library (the brief's
   questions 1 and 2): item 1 held.
2. The brief's starting position 7 is struck. The entry is the next
   part, ahead of the machinery, as a measurement that commits nothing:
   forms of the check that leave the dispatch loop the same instruction
   for instruction, read in the configuration that ships, under the rule
   written for decision 94 with a dated addendum. It bears on every
   Release app, not only on the tier.
3. The machinery part follows as the agent revised it: the model first,
   code into memory, units at run time, requests that do not keep their
   method alive, the verifier after events. One addition: a module bound
   at start and units made at run time share a process.
4. The part that compiles while the image runs measures first the arm
   that won the table without compiling anything at run time: the
   image's code made once and kept across launches, bound at start, with
   the compiler in the process only for methods installed later. A
   sample policy is measured only with a sampler that sees methods with
   no send and a set that follows special sends.
5. The tier stays off by default.

## For the owner (none blocks)

1. Which row stands for real code for a tier that pays back only on long
   runs? Recommended: a replayed development session of a minute or more,
   beside the two test rows.
2. Is the tier worth the parts after the machinery? Recommended: decide
   on that longer row, with kept code measured first.
3. Does less waiting count as a gain when it costs more CPU? The rule
   asked for both. A background compile reads 0.83 of the wait for 1.54
   of the CPU on a 5 s run. Recommended: both for a default, wall clock
   alone for an option the developer turns on.
4. Still open from decision 83: the return helper. Recommended no.

## Not verified

- Why form B moved `sends` by 31 percent: the send path's disassembly was
  not read by the agent or by the main session.
- Why two aligned builds differ by up to 47 percent in instructions at
  equal cycles. Executed alignment padding is the main session's reading.
- Why the sleep overshoots by 1.75 times at every gap from 390 to 1010 µs.
- The late arms' failing test: its cause is a reading.
- The compile thread at utility under load; anything at 8 workers; a
  hardened `kajo` with the entitlement.

## Found, not this part's

- The core's late-binding requests hold a replaced method alive until
  they are published. Only the test vehicle binds late today. The
  machinery part owns the fix, with the failing kernel test as its
  forcing test.

## Corrected by decision 97 (2026-12-10)

The 0.934 above (the interpreter's entry on the kernel's tests, "the main
session's run") was form B with the entry on over the same binary with
`KAJO_ENTER=0`, and that arm still made the decision at every activation
(the patch's own first lines say so). It was not a control. Against the
base binary's row of the same morning form B reads 0.951. Measured in
forms that turn off whole and leave `interpret` byte for byte as it is,
the entry reads 0.970 on the kernel's tests and 0.872 on the development
tests, and by the rule it is not built (decision 97). The 0.854 on the
development tests stands beside that 0.872.
