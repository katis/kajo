# 98. The native tier, compiling in the process, part 2a: code into memory, compiled before start

2026-12-10. Part 2a of `docs/modules/native-tier-compile.md` ("The
machinery in parts"), built by a build agent from 4af527c and verified by
the main session while the owner was away, from the files and with
launches of its own under a rule written first. Commits c651286, 0f8ed69,
60a1db6, e5b35a1, fa33192 (the final code commit, 11:34:48) and fb3548c
(the brief's section "Part 2a as built"). The core tier ran on fa33192:
`check-tier done core failed=2 9411s`
(`~/kajo-scratch/native-tier-compile/part2a/check/gates.log`).

What the part is: `kajo run` and `kajo test` take `--compile all` or
`--compile product`. Before the program starts, the lowering compiles the
image's methods into memory of the process and the VM binds that code at
start through the descriptor a module file binds through. Nothing is
compiled, published, unbound or freed while workers run. No protocol
changed and the model was not touched.

## Not met, said first

- **The core tier read `failed=2`, and it was not run again.** Neither
  failure is in code of this part.
  - `check-tier-test` failed 2 of its 234 checks, the two that need
    `sample` to write a file. `sample` waits at no CPU on this machine and
    writes nothing; the same two checks fail on 4af527c (2 of 232,
    `runs/check-tier-test-start.txt`). A system authorization dialog
    probably stands on the mini's screen: the process `SecurityAgent` has
    been alive since 2026-12-09 17:47:10, the evening lldb waited on a
    prompt in decision 91, and such a process ends with its dialog. Nobody
    looked at the screen. Not answered, not dismissed.
  - `tsan-load` failed one test,
    `randomProgramsAgreeWithTheirModelBoundLate(markingAlwaysOn)`: every
    one of its 30 seeds answered right and its counters read 0
    (`nativeSends=0`, `published=0`). Counted by the agent under a clause
    written first (`thin/clause.txt`, 13:28:06): 0 of 2 runs failed on the
    head and 0 of 2 on the start. The cause is read, not forced: that test
    and `randomProgramsAgreeWithTheirModelReplacingMethods` keep their
    counts in the same three tallies under the same key and each empties
    the key at its start and at its end. The gate's own file has the
    order: the replacing test's configuration started two lines before
    the late test read its zeros (`check/bundles/tsan-load.random.txt`,
    lines 316 to 324). The replacing test is part 3's (decision 88).
- **The gate over code in memory is not in any tier's list.** By the rule
  written before its time was measured (`rule/rule.txt`, 11:17:39) the
  configuration `memory` took 71 s against `native-golden`'s 180 s and
  30 s against `native-kernel-test`'s 96 s, both over a quarter. It is the
  weekly run's gate `native-memory` (100 s); a change to
  `scripts/native-check.sh` owes it.
- **The bar "instructions within 0.1 percent of the object file's" is a
  1-worker reading.** At 1 worker the worst kernel reads 0.062 percent
  (`arith`, the same in every launch: code in memory is not position
  independent and addresses its tables another way). At 8 workers the
  object file's own three launches spread up to 1.5 percent in
  instructions (`alloc`, `walk`), so no bar of 0.1 percent can be read
  there.
- **Resident memory is not given back to the system at a VM's end.** The
  blocks go back to the region and the next compile uses them again.
- **A hardened `kajo` is refused its region.** The copy made by hand
  (signed ad hoc with the hardened runtime, no entitlement) answers
  "Invalid argument" and runs interpreted. The distributed `kajo` now
  carries the memory front (7 746 936 to 7 986 328 bytes, 3.1 percent)
  and, signed as it is today, cannot use it.
- ThreadSanitizer sees the Swift side only. The region's lock, its
  mapping, the arenas and the write toggles are in the lowering (Rust),
  and the code is generated.
- The broken variant "code run before its instruction cache is cleaned"
  is not a test: this machine cannot fail on it.
- The lowering's own unit tests had failed since decision 92 (four of
  seven wrote the old facts version) and no gate runs them. Fixed here;
  still no gate runs `scripts/lower-build.sh test` (15 tests now).
- Not run: a device (the part is the Mac's and Linux's), an app, a
  hardened copy under a real identity.

## What was built

- **The lowering's second front** (`lower/src/memory.rs`): `lower_all`
  unchanged over `cranelift-jit =0.138.1` with a memory provider of the
  module's own. The lock gained 21 packages, all from this machine's
  cache, nothing fetched (`lock-added.txt`). One entry,
  `kajo_lower_memory`, with a release, an interface version and a test
  seam for regions. The facts' version, the lowering's interface, the
  native format version and the layout hash are unchanged.
- **The region.** One mapping of the process, 1 GiB of address space by
  default, reserved at the first compile (a process that never compiles
  maps nothing): code in its first half and data in its second, so the
  code reaches its tables. Mapped for JIT use on macOS, plain
  read-write-execute on Linux. A compile takes runs of 256 KiB from each
  half under the region's lock; its arena goes back whole when its owner
  ends. Write access is the compiling thread's, two toggles a compile;
  the instruction cache is cleaned before the descriptor is handed out.
- **Several VMs.** The VM is handed the code's owner with the module
  (`NativeCodeOwner`, behind `NativeTierConfig`; no settings struct grew)
  and ends it in `VM.destroy`, after the threads were joined. Ten VMs
  compiled, ran and ended in a region that holds four; two VMs compiled
  at once under the sanitizer beside twelve loops.
- **The options and refusals.** `--compile all|product`,
  `--compile-verify` (Cranelift's verifier is off by default here). A bad
  value, `--native` beside it and `--protocol` beside it are refused with
  a line (exit 2); a release image with a line (exit 1); a refused or a
  full region is a line on the standard error, `compileRefused=` on the
  run line, and the run goes on interpreted.
- **Counters**: eighteen `compile*` fields on the run line and in `kajo
  test`'s native event.
- **Gates**: the configuration `memory` of `scripts/native-check.sh`, the
  weekly gate `native-memory`, the Linux gate's `golden` piece (ten
  kernels compiled into memory, `memory=10`), `dist.sh` and `new-check`
  (the distributed `kajo` exports the six entries; every app binary still
  reads `lowering=0`).

## Numbers

| | |
|---|---|
| twelve kernels, memory against object, 1 worker | checksums, sends and native sends equal; instructions 0.9998 to 1.0006 |
| the same at 8 workers | checksums equal; instructions 0.993 to 1.001, inside the object arm's own spread |
| kernel image, `--compile all` | 271 of 271 tests; 3554 methods, 13.4 MB of code, 3.4 s of lowering |
| kernel image, `--compile product` | 271 of 271; 1207 methods compiled, 1620 bound |
| development image, `all` and `product` | 332 of 332; 4490 and 1374 compiled |
| one kernel | 33 to 38 methods, 56 to 79 KB of code, 16 to 22 ms |
| `libkajo_lower.dylib` | 3 633 776 to 3 790 000 bytes |
| hot path against 4af527c | 411 functions compared, 411 the same, `interpret` among them |
| aligned A/B | instructions 0.999 to 1.001 on every row; time 0.978 to 1.008 at 1 worker, 0.966 to 1.018 at 8 |
| gate times against e42e60d | within 5 percent but `soak` (237 s, 312 before); `linux` 1020 s (972 before) |
| test counts | the VM shard 591 (586), the Linux VM pieces 597 (592) |

## The main session's check

Rule written first
(`~/kajo-scratch/native-tier-compile/verify-2a/rule.txt`, 15:48:16).

- **The agent's raw rows, my reader** (`rd.py`, `read-agent.txt`): 144
  rows, no failed read; every checksum and send count equal between the
  arms; native sends equal to the fixture at 1 worker; the worst 1-worker
  ratio 1.00062 (`arith`), the doc's number.
- **My launches** (`rows.txt`, `read-mine.txt`): the twelve kernels once
  at 1 and once at 8 workers with `--compile all`. All 24 exit 0 with the
  agent's checksums, nothing refused, nothing declined, every compiled
  method bound, two toggles; native sends at 1 worker equal the fixture;
  my 1-worker instructions within 0.07 percent of the agent's memory arm.
- **The kernel image** (`t-all.err`, `t-product.err`): 271 of 271 in both
  modes, 3554 and 1207 methods compiled.
- **The refusals** (`refusals.txt`, `t-full.err`): five lines, each the
  doc's character for character, with the doc's exit statuses.
- **The hot path**: the agent's disassembly diff is from 11:47, after the
  final code commit, and fb3548c adds only the doc.
- **The code, read.** One worry and its answer: the code half is 512 MiB
  and an arm64 branch reaches 128 MiB, so I read cranelift-jit 0.138.1's
  relocation code. It reserves a veneer for every branch and uses it when
  the target is out of reach; a far branch costs three instructions and
  fails nothing. One small thing found: a panic outside the lowering's
  caught part of `kajo_lower_memory` would end the process, since it
  cannot unwind through a C entry.
- **Where my check was wrong.** My reader first asked every row for a
  field `ok=`, which `kajo run` does not print (it is the golden script's
  and the shells'), and marked all 24 rows; it compares checksums with the
  agent's rows now. My first `--native` refusal named a module that does
  not exist and met the loader's refusal instead; with a real module the
  line is the doc's.
- **Not in the hand-back**: the Mac's matrix has one `events` row that
  missed 1 frame of 1200; the margins table has one THIN row
  (`relocation.runKernel.true.stw`, 770 of 900 s in `tsan-load`, where
  three earlier tiers read 524 to 653 s).

## Decided by the main session (the owner may reverse each)

1. The part is recorded with its tier at `failed=2` and the tier is not
   run again: one failure is the machine's and the owner's to clear, the
   other a test fault older than the part whose cause the gate's own file
   shows.
2. The next part's step 0, forcing test first: the late-binding and the
   replacing random tests get tallies of their own; a gate runs the
   lowering's unit tests.
3. `native-memory` stays in the weekly run, by its rule.
4. No `madvise` now. It is decided with the allocator that frees spans
   while workers run.
5. The agent's two additions stay: `--compile` beside `--protocol` is
   refused until the part that serves; a fault that is not the system's
   (facts refused, the lowering failed, no lowering found) stops `kajo`
   with exit 1 and does not go on interpreted.
6. The machinery's next part is briefed by the main session after this
   record.

## For the owner (none blocks the next part)

1. **A dialog probably stands on the mini's screen**, since 2026-12-09
   17:47. Until it is answered or closed, `sample` waits, the test of the
   gate scripts fails two checks on any commit, a gate that finds a
   leftover process cannot sample it, and Monday's weekly run will read
   at least `failed=1`.
2. **Does the distributed `kajo` get the `allow-jit` entitlement?** It
   carries the memory front and its hardened signature refuses the
   region. Recommended: decide it when the tier's default is decided;
   until then `--compile` in the distributed `kajo` says its line and
   runs interpreted.
3. The agent's two, built as recommended: `native-memory` weekly; no
   `madvise` yet.

## Not verified

- Why `sample` waits. The dialog is inferred from the authorization
  process's start time and from lldb's wait; the main session did not run
  `sample` itself (a second request may put up a second dialog).
- The tallies as the cause of the `tsan-load` failure: read in the source
  and in the order of the gate's lines, 0 of 4 counted runs failed, no
  forcing test.
- The THIN margin: seen once, not repeated, no cause.
- Why `arith` executes 0.06 percent more instructions in memory: read as
  the tables' addressing, not disassembled.
- Whether the workers' pipelines can hold a stale instruction for code
  memory used again: this part starts its workers after the compile; the
  part that publishes while workers run owes the argument.
- The hardened refusal under a real identity, and with the entitlement.

## Found, not this part's

- The shared tallies (decision 58's lesson, twelve days later, in a test
  added by part 3).
- The lowering's unit tests, failing unseen for three modules.
- `lower_all` panics on an allocation error; this part avoids it by
  finishing a full compile in heap memory that nobody runs. A compile
  thread will meet it too.

## The owner's answers (2026-12-10)

In the session, the same day:

- On the dialog: "It's closed". Checked at 17:32: the authorization
  process is gone and `sample` answers in 1 s
  (`~/kajo-scratch/native-tier-compile/verify-2a/sample-after-close.txt`).
  Part 2b's tier passed `check-tier-test` whole (237 checks). What the
  dialog was is not known.
- On the entitlement: "Yeah, add allow-jit." The distributed `kajo` gets
  `com.apple.security.cs.allow-jit`; a small follow-up builds it (built the same day, decision 102). The
  Developer ID signature and notarization stay the owner's.
- "Fix the test issues." Part 2b's step 0 (decision 99).
- On the code memory, after "Can the memory be handed back? Or is that
  even an issue in practice?" was answered (it can, it is not an issue
  today): "Leave the memory to the later part." So decision 4 above is
  the owner's now.
