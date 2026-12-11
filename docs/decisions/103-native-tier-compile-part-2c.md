# The native tier, compiling in the process, part 2c: the compile thread

2026-12-10 and 11. Built by a build agent from 05d5915 under the brief
"Part 2c: the compile thread" of `docs/modules/native-tier-compile.md`
(the owner's direction of decision 100: built, then measured; no
measuring part first). Verified by the main session from the files and
with runs of its own under a rule written first, while the owner was
away. What was built, with every table, is "Part 2c as built" in the
module's doc; this record says what it comes to, what the main session
checked and what it decided.

`kajo run|test --jit all|product` starts a program interpreted and a
thread of the VM compiles its methods into memory of the process while
it runs. Off by default; no product uses it.

## What is not met, said first

- **Compiled code is reached late, as the brief expected.** Nothing
  decides what is hot and the interpreter does not enter compiled code
  at a send, so the thread lowers the image's methods in heap order and
  a method runs natively only when native code calls it, at a Process's
  start or resume, or at a poll inside a loop. On the kernel's 268 tests
  that do not sleep `--jit all` takes 13 percent off the wall clock
  (4.60 s against 5.28) for 61 percent more CPU (8.31 s against 5.16).
  The development tests (61 tests, 70 ms) end with 160 of 4490 methods
  compiled and are no faster. This is the next part's number to move.
- **The agent's sentence about the Smalltalk kernels was wrong for one of
  three.** "No native send ran and their time is the interpreter's" holds
  for `st-sends` (1419 ms against 1403) and `st-closures` (3219 against
  3196). `st-ivars` at 1 worker ran in 1338 ms against 1804, 26 percent
  faster, with no native send: its loop was handed to native code at a
  poll 22 433 times (`toNativeAtPoll`). The process's CPU there is 1.52
  times the interpreter's, not "2 to 2.1" (2.08 and 2.03 on the other
  two). Found by the main session reading the agent's own table.
- **A fault the model could not show was found by the random programs
  and fixed:** a unit can retire while its batch is still being
  published (the model's unit holds one group). The fix has a forcing
  test and a broken variant; the model was not changed.
- **A starting position of the brief was wrong:** a Symbol's or a
  class's body may not be read "inside a participation". The compile
  thread keeps no epoch word, so the relocator can free a block under
  such a read. The facts reader reads only the method and what is
  pinned for good with it.
- **No seeded scenario** for the compile thread.
- **The random programs alone reach little compiled code:** published
  while workers ran is printed and not asserted in the plain test, and
  read 0 in four of eight configurations. The replacing test publishes
  while the program runs in every configuration.
- **The QoS question is not settled.** Under twelve busy loops at utility
  the thread was the last parker of the longest stop in two runs of
  three (9.6 and 13.9 ms); raised to user-initiated for each
  participation its longest read 0.07, 8.5 and 1.8 ms. Six runs, in a
  command-line process whose user-initiated is the loops' own priority.
  The raise is built and kept.
- **Two thin margins in the tier's loaded sanitizer gate:**
  `jit.running.end` 512 of 600 s (a new test, twenty million loop
  iterations, not sized for the sanitizer) and
  `relocation.runKernel.true.stw` 740 of 900 s (571 and 770 in the two
  tiers before).
- **The A/B at 8 workers:** `st-sends` 1.081 where the start against
  itself read 0.953 to 1.051, at instructions 1.001, with `interpret`
  and every checked function but two named ones the same. Cause not
  established (decisions 66 and 72).
- **Code memory:** each batch takes at least 256 KiB a half, so the
  kernel's tests reached a code high-water mark of 31.5 MB for 14.3 MB
  of code. Part 2d's.
- **Cranelift's verifier is off in the compile thread** and no option
  turns it on (`--compile` has `--compile-verify`).
- **Two tests print the count that proves them and do not assert it:**
  `aUnitThatRetiresMidBatchSendsItsLaterRequestsToALaterUnit` passes on
  "the hook fired and the verifier is silent" (its `deferred=62` is
  printed; the broken twin's failure shows the unit does retire there),
  and `methodsAreCompiledAndPublishedWhileAProcessRunsThem` prints
  `whileRunning=65` and asserts only that groups were published. Found
  by the main session's reading.
- Not done by hand: a hardened copy's refusal message under `--jit`
  (shown through the seam and a unit test); the Linux build's one new
  warning is not named.

## What was built, in short

- **Step 0, the lowering answers its errors** (ed350c7). `lower_all`
  answers a result; a full region is an allocation error and the heap
  overflow is gone; a method that fails to lower is declined with its
  reason, its undefined functions become traps and the rest of its batch
  stands; a refused region's message names `allow-jit`;
  `kajo_lower_object` runs inside one catch. Three unwraps stay, each a
  row of a table test. The six objects of `kajo aot` (two images, three
  configurations) are byte for byte what they were. 22 unit tests (17).
- **Step 1, the model** (b431bf6): three configurations with a unit made
  at run time, a span allocator and the facts read in a participation;
  no violation in 19 472, 633 032 and 246 329 states, under sequential
  consistency too; a new rule (`factsInside`) and four old ones each
  find their claim; 81 tests (74).
- **Step 2, units made at run time** (64de156): 4096 unit slots reserved
  at the bind, `made` the slots in use, a span of the one resume table
  from a first-fit allocator, the tail given back after the lowering, an
  arena a unit released at the VM's end, a retired unit's span back to
  the allocator after the code epoch. A module file beside `--jit` is
  unit 0; `--compile` beside it is refused.
- **Step 3, the compile thread** (64de156, 3f7a05f, b46b13d): one thread
  a VM, the publisher. A batch of up to 32 requests: the facts read
  inside one participation with a poll between methods, the lowering
  outside the VM with no lock, each group published in a participation
  of its own with the slot read again, the unit's state read, the hash
  compared again, the unit registered before its first line. It waits
  untimed on the request queue when idle. A full or refused region, no
  span or no slot stops the compiling with a line and the program goes
  on.
- **Tests:** `JitTests` (19: the facts equal the image file's for 71 of
  71 methods; forcing tests through the publisher's hook for a forward
  after the facts, a death while lowered and before the facts, the
  mid-batch retirement, a span held while a worker is inside, a full
  region, several VMs, a VM ended mid-batch); five broken variants, each
  a named message of the native verifier; the random programs under the
  compile thread with and without a replacing thread, eight
  configurations of ten seeds, in every test gate.
- **Gates:** the configuration `jit` of `scripts/native-check.sh` and
  the weekly gate `native-jit`, weekly by a rule written first (95 s
  against `native-golden`'s 177 and 103 s against
  `native-kernel-test`'s 96, both over a quarter).

## Measured (the agent's `runs/measure-1/table.md`; three launches an arm, interleaved; a system indexer at about one core beside)

| Row, 1 worker | interpreted | `--compile all` | `--jit all` |
|---|--:|--:|--:|
| nine kasm kernels | 1414 to 3604 ms | 212 to 3178 ms | 1 to 8 percent behind `--compile all`; the last publication 17 to 25 ms after the thread's start |
| `st-sends` | 1403 ms | 299 ms | 1419 ms |
| `st-ivars` | 1804 ms | 438 ms | 1338 ms |
| `st-closures` | 3196 ms | 1442 ms | 3219 ms |
| the kernel's 268 tests, the tests' own time | 5231 ms | 3409 ms, and 3.4 s of compiling before | 4476 ms |
| the same, wall clock and CPU of the process | 5.28 s, 5.16 s | 7.03 s, 6.90 s | 4.60 s, 8.31 s |
| the development tests (61) | 69 ms | 44 ms, and 4.4 s before | 72 ms |

At 8 workers the test rows read within 1 percent of these. The kernel's
tests under `--jit all`: 3554 methods lowered in 127 batches, 3.85 s of
the thread's CPU, the last publication 4.11 s after its start.

## The tier

`check-tier done core failed=0 9818s` on d66403f, which differs from the
final code commit b46b13d in one test file (`StopsByKindTests`); f71aea4
after it is the doc. 30 gate lines: the core tier's, `check-tier-test`,
and `native-late`, `native-memory`, `native-jit` and `lower-test` owed by
the changed scripts and `lower/` (9127 s with 23 in part 2b). `tsan-load`
3083 s (2983), `linux` 1145 s (1057). The VM shard 618 tests (599), the
random shard 7 (5), the Linux VM pieces 626 (605). `interpret` the same
instruction for instruction; 409 of 411 checked functions the same, the
two that differ copy `NativeBinding` by value and see its three new
fields. The matrices: no failed launch, no wrong checksum, no fallback.

## The main session's check

Under a rule written first
(`~/kajo-scratch/native-tier-compile/verify-2c/rule.txt`, 2026-12-11
03:06:21, before any run of its own and before the code was read).

- R1: the tier's log reads `failed=0` on d66403f; the two commits after
  the final code commit change one test file and one doc.
- R2: every by-hand output the doc names is later than the final code
  commit (23:33 to 00:14 against 23:25:16); the disassembly list names
  `interpret` as found and the same.
- R3: `just model-check` on the head: 81 tests in five runs, rc 0. The three
  compile-thread configurations read the doc's state counts (19 472,
  633 032 and 246 329, no violation, under sequential consistency too),
  and each rule's test, read in the source, asserts a named claim with
  the rule off, not only a difference.
- R4: `swift test --filter JitTests` in a plain build: 19 tests passed. The
  five broken variants' lines read `failures=` 1, 1, 1, 63 and
  `releasedInside=1`; their unbroken twins read 0.
- R5: `NATIVE_CONFIGS=jit scripts/native-check.sh golden`, then `kernel-test`:
  rc 0 each. Twelve kernels right at 1 and 8 workers with sends as
  interpreted, 6966 groups published while workers ran; the kernel's 271
  and the tools' 332 tests passed under `--jit all` and `--jit product`
  (2089 to 4616 groups published a run, 29 to 43 units retired, the
  native verifier silent).
- R6, the reading of `Sources/KajoVM/Native/NativeCompile.swift` and
  what it calls: no finding.
  a. The facts are read between `enterVM` and `leaveVM`
     (`NativeCompile.swift:465-496`), the method from its slot after
     each poll (`:467-471`), from the method, its bytecodes, its literal
     frame and its block methods, each pinned for good where it is made
     (`Loader/MethodBuilding.swift:70,118,129,134`); what leaves the
     participation is values (`NativeMethodInfo`).
  b. `requestLock` is taken around a slot's read or release, the queue
     and the reuse record, inside a participation at
     `NativeCompile.swift:606-608` and `NativeRetirement.swift:332-335`
     with no poll under it; the wait holds it outside the VM
     (`NativeCompile.swift:352-362`).
  c. A retired unit's span goes back on a reading of the workers' words
     taken for that unit after its state's load
     (`NativeRetirement.swift:275-296, 325-335`), decision 89's rule
     kept, and the words are read again at the reuse for the verifier.
  d. The unit's entries, then its state, then `made`, then the line
     (`NativeCompile.swift:643-653`).
  e. `VM.shutdown` joins the thread first (`Workers/VM.swift:359`);
     `unbindNative` releases the arenas in `VM.destroy`
     (`Native/NativeBinding.swift:482`).
  f. A unit never registered: its span back at once in two pieces that
     sum to what was taken (`NativeCompile.swift:551, 574`), its arena
     in the list released at the VM's end (`:535`), its slot not used.
  Read and not a fault: after a method's failure the lowering clears its
  context and makes a new builder context before it goes on
  (`lower/src/lib.rs:2072-2073`).
- R7: three of the four numbers hold (1419 against 1403; 160 of 4490;
  61 percent more CPU). "14 percent of the wall clock" is 13 (4.60 of
  5.28 s); 14 is the tests' own time. The CPU ratio is 2.08, 1.52 and
  2.03, and `st-ivars` is the row the agent's sentence missed (above).

Not run by the main session: the tier, the sanitizer, Linux, the
devices, the A/B.

## Decided by the main session (the owner may reverse each)

1. Recorded as built. Nothing turns the tier on by default.
2. The agent's three questions as it recommended: the raise for a
   participation stays and is measured again on a device with the next
   part; the order of the compile work is the hot counters' to decide;
   a seeded scenario comes with the interpreter's entry.
3. Step 0 of the next part: `jit.running.end` sized for the sanitizer;
   the two tests above assert their counts; the model's unit given two
   groups, if its state count allows, so that the mid-batch retirement
   has a claim that finds it; a counter of spans a later unit took from
   a retired one (the random programs print `reused=0`, which counts the
   module files' form only).
4. The brief's three questions as built (the option's name; a module
   file beside `--jit` allowed; utility QoS with the raise).
5. The next part is hot counters and the interpreter's entry, briefed
   by the main session next.

## Not verified

- Why `st-sends` at 8 workers read 1.081 in the A/B.
- That a later unit took a retired unit's span in any run (the model
  reaches it; one test shows the span given back; no counter says it was
  taken again).
- The compile thread under the seeded scheduler, on a device, in an
  app.
- The step 0 object comparison cannot be repeated from what is kept (the
  start's lowering was removed).

## Beside it: the weekly Cranelift trial's first run

The scheduled task `kajo-cranelift-upgrade-check` started its first run
on 2026-12-11 at 03:13:45, in a session of its own, and has read
"needs input" since five seconds later: it waits for the owner to answer
a request of the app in that session. The main session held its own
runs until then so that the trial would find the machine free, answered
nothing and started its runs once the trial was seen waiting. No trial
was made; `~/kajo-scratch/cranelift-upgrade/log.txt` does not exist.
What the request is was not read.

## Files

- The doc: `docs/modules/native-tier-compile.md`, "Part 2c as built".
- The model: `docs/models/native-tier.md`, "Part 2c of the compiling
  module".
- The agent's work: `~/kajo-scratch/native-tier-compile/part2c/`
  (`check/` the tier, `gates/run1/` the checks by hand, `gates/disasm-1/`
  the disassembly diff, `runs/` with `measure-1/`, `qos-1/`, `qos-2/`,
  `random-jit-2.txt`, `jit-tests-5.txt`, `tsan-new/`, `rule/` the gate's
  rule, `ab-control/`).
- The main session's check:
  `~/kajo-scratch/native-tier-compile/verify-2c/` (`rule.txt`,
  `rule-time.txt`, `r3-model-check.txt`, `r4-jit-tests.txt`,
  `r5-golden.txt`, `r5-kernel-test.txt`).
- The record: `~/kajo-scratch/native-tier-compile/record/103.md`,
  `record103.py`.
