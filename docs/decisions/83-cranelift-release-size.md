# Release with Cranelift, the size part: one lever built, the module 1.51 of the C product's text

Decision 82's answers 2 and 4 (the owner, 2026-12-08: "Agree on the
others"): size as a part of its own before part 5, built by a build
agent, verified by the main session. Built 2026-12-08 from
`docs/modules/cranelift-release-size.md`, whose "As built" section holds
the tables. Starting commit f68f9a1, final code commit f61c73d. The core
tier ran on e83c093, which differs from f61c73d in one doc file:
`failed=1`, 21 gates, 10 105 s
(`~/kajo-scratch/cranelift-size/check/gates.log`). The rule's copy is
timed 07:35:47, eleven minutes before step 1's first file.

## Not met and not verified, said first

- **The size verdict by the rule's text is "does not stand", on both
  images.** The lowering's product module is 3 460 428 bytes of text on
  the kernel image, 1.510 of the C product's 2 291 296, and 3 460 600 on
  the Sample's image, 1.510 of 2 292 348. Before this part it was 2.087
  and 2.086. "Near" needs 1.35 and "stands" 1.15. One lever passed the
  rule.
- **The tier read `failed=1`**, on one test of `swift-test-load` that is
  not this part's:
  `ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory` read
  another test's file (`Planted.class.st`) in its target's directory.
  Counted under a rule written first (`thin/rule.txt`, 12:10:11), the
  two commits interleaved under twelve loops: the head failed 2 of 40
  runs and the starting commit 1 of 40. By the rule it was there before
  this part. The diff touches nothing under `Sources/KajoDev` or the
  tools' tests. The tier was not run again; every other gate read rc 0
  and `leftover=0`. Decision 56 had recorded this test failing once. Its
  cause is a reading (one test's `FakeTarget` reply reaching another
  test's host), not shown.
- **A second lever failed its clause by 0.003.** A return helper
  (`rethelper`) takes 9.2 percent of the text for 1.2 percent by the
  geometric mean, and `fib` read 1.075 against a limit of 1.072 (5
  percent and s = 0.022). The control arm's own `fib` read 1.019 in that
  run, and in the Mac bar's run the same arm read 1.054. The agent took
  the strict reading, as the brief said, and wrote the other one down
  before step 3. With it the module would be 1.323 of the C product's
  text, "near".
- **"Faster than the C product" is one kernel.** The lowering's product
  over the C product reads 0.918 (Mac), 0.888 (iPhone) and 0.887 (iPad)
  by the geometric mean of twelve kernels. Without `floats`, where the
  lowering has an inline path and the C product has none (0.23 to 0.28),
  the other eleven read 1.022, 1.004 and 0.990: level, with `arith` 16
  percent slower on the Mac and the iPhone and `fib` 11 to 13 percent
  faster everywhere. The main session's arithmetic over the agent's
  tables.
- On the iPhone `walk` is still slower than interpreted: 1.080 for the
  lowering, 1.081 for the C product (the owner: later work).
- The iPhone's block ran at "serious" for 153 of its 300 launches, every
  arm alike by the rotation; the iPad's 300 were nominal.
- The cold function's jump table and its entry blocks are 9.0 percent of
  the text and were not bounded: a smaller table changes what the VM
  reads, which the brief kept out. The per-pc data tables were not
  measured. The helper was not measured on Linux (the Linux gate's tests
  run it).
- The first `scripts/device.sh build` for the iPhone answered rc 1 with
  no error line; `xcodebuild` alone then built and `device.sh` installed.
  Not looked into.
- "Each lever off and on in the golden gate" is the gate's existing
  configurations (`lowered-subset` on; `lowered` and `lowered-plain`
  off, with every method). The subset with the helper off runs in no
  gate.
- The agent's run of "the whole VM suite on the lowering" was
  `--filter KajoVMTests` (541 tests, passed). The main session ran both
  bundles, as in part 3: see "Verified by the main session".
- In the iPhone's tier matrix two `mainload` rows under the oracle
  (`young=stw`) missed 1 and 3 frames of 1200 with a longest scavenge
  stop of 24.69 ms (14.92 and no miss in part 3's matrix); 51 of its
  rows ran at "serious". Seen once; the VM's code is unchanged but for a
  counter word.

## What was built

- **Step 0: the native float path counts its answers.**
  `FloatPathCounters.nativeFloatAnswers`, a word of the worker that the
  lowering's inline SmallFloat path bumps, `nativeFloatAnswers` on the
  run line. Its bound first: on `floats` the counter arm read 1.023 with
  the control arm at 1.031 and cycles 0.1 percent apart.
  `theSmallFloatPathAllocatesNothing`, which failed under the lowering's
  harness on the starting commit (`smallFloatAnswers` 0 of 300 000),
  reads the counter of the engine that took the path, and
  `theInlineFloatPathCountsItsAnswers` is new. The offset reaches the
  lowering in its facts as `W_NFLOATS`, outside the layout hash, so every
  C module is byte for byte the starting commit's
  (`step3/c-identical.txt`).
- **Step 3: `--cold-send-helper`** (`--no-cold-send-helper`,
  `LOWER_COLD_SEND_HELPER`, `AOTOptions.lowerColdSendHelper`): a send in
  a cold function is one tail call of a shared `k_send` that holds no
  ordinary call. On in the lowering's product configuration, off under
  `--full`. Its broken variant `brokenLowerHelperNoCount` counts 10 sends
  of 20 in
  `theColdSendHelperCountsItsSendsAndItsBrokenVariantDoesNot`.
- **A ceiling in `native-cc`**: the gate fails when the lowering's
  product module passes 3 529 637 bytes on the kernel image or 3 529 812
  on the Sample's (the measured text and 2 percent);
  `KAJO_SIZE_CEILING_KERNEL` and `KAJO_SIZE_CEILING_SAMPLE` set another
  by hand, and with 3 000 000 the gate failed with rc 1.

## What was measured

Step 1, the Mac, with nothing built (`step1/`). An uncommitted build gave
every instruction the lowering makes a source location naming what it is
for, and Cranelift's map from byte ranges to source locations gave the
table; that build's text is the plain build's byte for byte.

| Of the product module's text | The lowering | The C product |
|---|--:|--:|
| hot functions | 42.4 % | 58.9 % |
| cold functions | 54.4 % | 29.2 % |
| activations | 3.1 % | 9.9 % |
| shared functions | 0.05 % | 2.0 % |

By what the bytes are for: sends 35.8 percent, polls 13.8, returns 9.7,
special sends 6.5, the cold function's jump table and entry blocks 9.0;
slow paths 21.6 percent in all. Cold functions are entered 0 to 180 139
times a run against 29 299 to 330 510 002 entries into hot ones.

The bounds, one run of eight arms, five rotated launches, the control
arm's s = 0.022:

| Lever | Text | Geomean | Worst kernel | By the rule |
|---|--:|--:|---|---|
| the send helper in cold functions only (`coldsend3`) | -27.6 % | 1.005 | `arith` 1.041, cycles 1.007 | passes, built |
| the send helper everywhere, no ordinary call (`sendhelper3`) | -50.3 % | 1.023 | `fib` 1.188 | fails |
| part 3's send helper (`sendhelper`) | -50.3 % | 1.071 | `fib` 1.394 | fails |
| a return helper (`rethelper`) | -9.2 % | 1.012 | `fib` 1.075 | fails by 0.003 |
| hot functions at entry and loop targets only (`hotfew`) | -33.0 % | 1.052 | `st-closures` 1.361 | fails |
| the return helper in cold functions, merged slow blocks, cold functions at `speed_and_size` | -4.5 %, -0.5 %, 0 | | | not bounded |

Why part 3's helper cost `fib` 50 percent: it held two ordinary calls,
and Cranelift, which has no shrink-wrapping, then saves and restores
eight callee-saved registers on the helper's hit path too. A helper that
only tail-calls saves none: `fib` 1.394 became 1.188. What is left is a
second dispatch per send.

Of the brief's eight starting positions, two were wrong: slow paths are
22 percent of the functions, not more than half, and a helper for a
send's slow half saves 0.5 percent, not 15.

The Mac bar (`bar/`, s = 0.036): the product after over the product
before 1.002 by the geometric mean, worst `arith` 1.037 (cycles 1.007,
instructions 1.000); golden right at 1 and 8 workers. The devices, five
rotated runs of five arms (`device/`): after over before 1.000 on the
iPhone (worst `arith` 1.020) and 1.001 on the iPad (worst `sends`
1.007), every clause of the lever rule held on both, every launch
correct.

The frontier, for the owner; nothing was built for it:

| Reaches | Configuration | Text, of the C product | Geomean | Worst kernel |
|---|---|--:|--:|---|
| (built) | the cold send helper | 1.510 | 1.002 | `arith` 1.037 |
| 1.35 | with a return helper everywhere | 1.323 | 1.015 | `fib` 1.054 (1.075 in step 1) |
| 1.15 | the send helper everywhere | 1.036 | 1.023 | `fib` 1.164 (1.188 in step 1) |

With every method (`--full`) the helper takes the module from
12 073 092 to 8 310 020 bytes; no gate builds that.

## The tier

`failed=1` in 10 105 s on e83c093 (10 688 s for part 3's): the one
failure above. `tsan-load` passed with no sanitizer report (535 VM tests,
533 in part 3's); `native-golden`, `native-kernel-test` and `native-cc`
in their five configurations; the fuzzers "libFuzzer build: ok" four
times; `just arc-check` 162 of 162 names; the Linux gate 1832 s of its
3600 s bound with 540 tests a VM piece and 12 of 12 loops; the aligned
A/B at 1 worker 0.983 to 1.004 with instructions 1.000 on every kernel
(at 8 workers 0.962 to 1.047 with instructions 0.999 to 1.003); no
margin row THIN. Both matrices rc 0, no fallback, no failed launch.

## Verified by the main session

From the agent's files: the commits and the clean tree, no process left,
the gate log line by line and each gate's output, the test counts
against part 3's, the sanitizer reports (none), `shell-report.py --bar`
over both matrices, the bounds, bar and device tables against their raw
rows, the rule's time against step 1's files, the choice's commit
(08:07:42) before step 3's (08:11:58), the thin test's counts, the code
diff read whole.

Run by the main session on 16c4dd0 (the code is f61c73d's), the whole
suite on the lowering's modules, both test bundles as in part 3
(`KAJO_NATIVE_PRODUCER=cranelift KAJO_NATIVE_HARNESS=1
KAJO_NATIVE_RUNTIME=1 swift test`,
`~/kajo-scratch/cranelift-size/verify/suite-native-lowered.txt`): "Test
run with 541 tests in 8 suites passed after 1001.225 seconds" and "Test
run with 219 tests in 41 suites passed after 86.845 seconds", rc 0. Part
3's run of the same line read 539 with one failure and 219; the failure
was `theSmallFloatPathAllocatesNothing`, which step 0 fixed. The model
package's new tests ran for 21 s beside this run (12:34:48 to 12:35:09),
which measures nothing.

Not verified by the main session: the device rows were read from the
agent's files and not run again; the scratch builds (3.8 GB) the agent
removed are not there to rebuild the bounds' arms from, only their
patches (`step1/patches/`).

## Decided by the build agent, reversible

- The lever is the lowering's own switch, not the C generator's
  `--cold-minsize`, and like it is off under `--full`.
- `W_NFLOATS` is outside the layout hash, so a change of the worker that
  moves it without moving a hashed field is not refused at bind.
- The levers were built over the step 0 commit and measured against the
  starting commit's module, as the rule names the base.
- The frontier's arms come from step 1's uncommitted bounds build.
- `native-cc`'s ceiling, as the brief recommended.

## Found, and not this record's

- `ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory` fails
  under load on both commits (3 of 80 runs), a file of the test beside
  it in its directory.
- The lowering's aarch64 code spends 13 percent of the product's text in
  tail-call instructions with their argument moves and 15 percent in
  constants and address arithmetic the optimizer places.

## Open questions

Nothing here holds part 5 back (the owner, 2026-12-08: "Remove anyway").

1. Is the return helper built, which takes the module to 1.32 of the C
   product's text for 1.5 percent by the geometric mean and 5 to 7
   percent on `fib`? Recommended: not now. Its cost is on `fib` and
   sends, where the later iPhone work will measure anyway; read it on
   the devices then.
2. Is the send helper everywhere built (1.04 of the C product's text,
   2.3 percent by the geometric mean, `fib` 16 to 19 percent)?
   Recommended: no.
3. Does `native-cc`'s ceiling stay? Recommended: yes.
4. Does `W_NFLOATS` move into the layout constants when part 5 removes
   the C generator? Recommended: yes, in part 5's brief.

## The owner's answers

2026-12-08, to question 1 as the main session put it (a shared helper
for returns would bring the module from 1.51 to 1.32 of the old size for
about 1.5 percent of speed on average and 5 to 7 percent on `fib`;
should it be built?): "not now". The return helper is not built. It is
decided again with the later work on the iPhone's speed, where sends and
`fib` are measured anyway. Questions 2 to 4 were not put to the owner in
that message and stay open with their recommendations. Recorded with
part 4's record (decision 84), because a build agent's unverified
commits sat on master when the answer came.
