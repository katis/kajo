# The hot JIT's set-up: the image is loaded once, and the default stays interpreted

2026-12-12. Brief and "As built": `docs/modules/jit-setup.md`. Built by a
build agent from b1a89b0; the final code commit is 3b6de6d. Verified by
the main session with a reading, launches and a probe of its own while
the owner was away. Work files: `~/kajo-scratch/jit-setup/`.

## What is not met, said first

- **The Kajo app still does not run the hot JIT by default.** Part A's
  rule, run again as written with the typing rows on an interval that is
  no multiple of a frame, read no on four clauses of nine. One of the
  four is a clear cost and it alone decides: typing on an otherwise idle
  Mac missed 66 to 73 frames of 1384 under the JIT against 50 to 65
  interpreted (medians 71.0 and 56.5), with the main thread 2 percent
  busy in both arms, one host stop in each and the same typing latency.
  What the display missed there is not shown by any field of the row.
  Beside the storm the same row reads 32.0 against 31.5.
- **The other three failures do not show a cost.** The scripted session
  idle and beside the storm each failed by 0.5 frames with their arms'
  own launches spanning 5 to 19 frames, and beside the storm the
  interpreted arm has two modes (three launches of 4.4 s and three of
  12 s), so its median stands for neither. The Kajo app's first frame
  failed by 6.5 ms (+26.5 against a bound of 20) because five of its ten
  JIT launches started late; the main session's probe found every eighth
  launch late whichever engine was asked for (below), and without the
  late launches the difference is +9.7 ms in the agent's rows and +18.5
  in the probe's.
- **The rule had a weakness part A's record had named**, and the brief
  said to run it as written all the same (the main session's brief): a
  bound from the halves of six launches is two medians of three.
- **The core tier read `failed=1`** on 3b6de6d and was not run again:
  `tsan-load`, on
  `GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)`,
  whose wait of 600 s ran out with seven Processes live. No file of the
  module is on its path. Alone under the sanitizer beside twelve loops
  it failed 0 of 3 runs on each commit (111 to 115 s); in the forty-nine
  other kept loaded sanitizer tables its wait read 127 to 442 s. Whether that run
  was late or stuck is not shown: the failure line says nothing of where
  the seven stood.
- **Three refusals changed.** An image that does not load is no longer
  the set-up's refusal `image`: the host's own load error says it.
  `kajo test --jit hot` on such an image exits 2 where it exited 1. And
  `kajo test` on such an image prints `engine=jit-hot` on the summary of
  a run that loaded nothing, which is wrong.
- **One A/B row is past the start's own spread**: `st-closures` at 1
  worker, 1.014 in time and 1.015 in cycles at instructions 1.000, with
  all 411 checked functions the same and the loop at 32 mod 64 on both
  sides, moved 5888 bytes. Read as placement; not shown.
- **Step 2c named no cause.** In its six launches an arm the JIT's arm
  missed no more frames than the interpreted one (42 against 44) and
  the three steps differ inside each arm's spread.
- **Step 3 ran on 0226a6d's shell**, not the final commit's; the commits
  after it change the gate scripts, the doc and one attribute.
- **Two seams are read from the environment in product code**
  (`KAJO_JIT_UNIT0_FAIL=1`, `KAJO_JIT_BROKEN=nosecondhalf`), as
  `KAJO_COMPILE_REFUSE` is.
- **Found by the main session's reading**: the doc comment of
  `ShellPause` now sits above `ShellJitWindow` in
  `Sources/KajoVM/Shell/Shell.swift`.

## What was built

- **The image is loaded once.** A JIT's set-up is made in two halves.
  `JitSetups.make` is the first: the mode, the release flag from the
  image's header, the settings, the region's record, the memory front
  and its interface, each refusal where it was. The second half (unit 0
  from the loaded image's nil, true and false, and for `product` the
  methods' facts and the subset) rides in the options
  (`Headless.Options.jitAfterLoad`) and is run by the host that loads
  the image, after its own load and before its VM is made, on the thread
  that makes the VM (`Headless.afterLoad`, called by `ShellVM.init`,
  `Headless.run` and `Headless.test`). A refusal there does what a
  refusal of the first half does: a default falls back with its word and
  line, an explicit `--jit` says its line and goes on or stops before
  anything runs or serves. No file under a core directory changed but
  `Sources/KajoAOT/Jit.swift`; no settings struct grew.
- **What it bought.** In the Mac shell `engine-chosen` to `runtime-made`
  went from 176 and 187 ms to 67 to 71 ms, against 57 to 59 interpreted.
  The first frame of `mode=dev` reads +15.8 ms over interpreted where
  part A read +125. `kajo test` on the kernel, ten launches an arm:
  10.20 s to 10.14 s of wall clock, 5.125 s to 5.055 s of CPU.
- **A gate that asks for code.** The gates `apps` and `mac-shell-tests`
  launch the Mac shell as `mode=tests jit=hot` and fail unless every
  test passed under `engine=jit-hot` with no fallback and `jit_lowered`
  and `jit_entered` above 0. The failing run is `KAJO_COMPILE_REFUSE=1`.
- **Typing latency is a phase, shown.** Twenty interpreted launches at
  the default interval (50 ms, six frames at 120 Hz): p50s from 1.18 to
  8.26 ms, 18 of 20 launches with p99 within 1 ms of their p50. Twenty
  at 51.3 ms: p50s from 4.36 to 4.53 ms. The launch argument
  `typing-interval-us=<n>` is new; the default interval stays 50 ms.
- **What a session row says now**: the stops inside its window by kind,
  the compile thread's and the main worker's counters over the window
  (`ShellVM.jitWindow()`), and each named step's own longest main turn.
- `ImageLoadTally` counts image loads and walks of every method's facts
  on the thread a test counts on; `JitSetupTests` (5 tests, 6 cases)
  read `loads=2 facts=1` on the start with the tally alone and `loads=1
  facts=0` on the head (`loads=1 facts=1` under `product`).

## The main session's check

The tier, the launches, the tables and the probe are in the module's doc under "The main session's check". In short: the main session's own builds of the head gave one load in every host, 271 of 271 tests in the Mac shell under `jit=hot` with code compiled and entered, each fallback with its one line, the serving default and the refusal table line for line as the agent's; its reading of the diff found no fault in the seam (a misplaced comment, and the engine named for a run that loaded nothing); its own reader over step 3's raw launches gives the agent's medians; and a probe of forty launches found every eighth launch of the Kajo app late whichever engine was asked for, in the agent's rows too, so the first-frame clause failed on the order of launches.

## Decided by the main session

The owner may reverse each.

1. Recorded with the tier as it read. The one failure is a wait on a
   clock in a test the module does not reach; it is step 0 of the next
   module (a wait on the collector's own progress, and a failure line
   that says where each Process stood).
2. The default stays interpreted. The rule's letter says so on four
   clauses; the main session reads one of them, typing idle, as a cost
   and the other three as no evidence either way.
3. The Kajo app's first-frame clause is read as an artifact of launch
   order and not as the set-up's cost: the set-up is about 9 to 10 ms.
4. The three changed refusals are accepted, but for the engine named for
   a run that loaded nothing, which is fixed in the next module's step 0
   with the misplaced comment.
5. The two seams read from the environment stay.
6. Next is where an image may be saved (`docs/modules/image-save-path.md`,
   briefed), with a build agent. After it a small measuring module on
   typing idle under the JIT: the frame gaps' times beside the compile
   thread's batches, the main worker's declined entries by reason, and
   the rule written again from what its two runs taught (a bound that is
   no tighter than an arm's own range, the window's length beside
   anything counted in it, the first-frame rows read without launches
   that were late before any engine code, more than six launches an
   arm). Then the rule again, then part B, then inlining.

## For the owner

One question, not blocking: should the Kajo app run the hot JIT by
default now, with the one cost that was measured (typing on an otherwise
idle Mac misses about 15 more frames in 11.5 s, 5.1 percent of frames
against 4.1, cause not known; nothing else differs and the scripted
session is 16 percent shorter)? Recommended: not yet; one measuring
module first, since the cause is not known and `jit=hot` turns it on for
whoever wants it today.

## Not verified

- Why typing idle misses more frames under the JIT.
- Why the interpreted scripted session beside the storm takes either
  4.4 s or 12 s.
- Whether "every eighth launch is late" counts launches or about 30 s
  of wall clock (the launches were 3.8 s apart in both runs), and what
  on the machine does it.
- Whether the thin test's run was late or stuck.
- The start's failing run of the load-counting test is the agent's file;
  the main session ran the head.
- The default on a `kajo` built by Xcode's toolchain; an app whose code
  is in a debug dylib; Linux under `--jit`.

## Gates

The core tier on 3b6de6d, the final code commit (the commits after it change the module's doc only): `check-tier done core failed=1 10764s` (`~/kajo-scratch/jit-setup/check/gates.log`; 10 290 s the tier before), 24 gates, every end line `leftover=0`. The failure is `tsan-load` (3522 s): `GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)` in the VM shard, 600 of 600 s with seven Processes live, the margins table's one PAST row; no THIN row. Counted alone under the sanitizer beside twelve loops under a rule written first: 0 of 3 on b1a89b0, 0 of 3 on 3b6de6d. Not run again. `check-tier-test` 262 checks. The compiler shard has 230 tests in 45 suites (220 in 44 before), the tools phase 41, the VM shard 651, the random shard 9, the resume shard 2; the Linux gate's VM pieces 661 tests each. `apps`: `compiler macos: KajoAOT=994 KajoAppJit=14 lowering=10 lower_entries=8`, `compiler ios:` 0 of each, `tests jit=hot: total=271 failed=0 errored=0 engine=jit-hot jit_lowered=506 jit_entered=4330259`. The A/B: the loop at 32 mod 64 on both sides; every 1-worker row within 0.995 to 1.002 in time at instructions 1.000 but `st-closures` (1.014 in time, 1.015 in cycles; the start against itself 0.992 to 1.009 and 0.992 to 1.002). The disassembly diff on the final code commit (its file 20:57, the commit 17:30): 411 of 411 functions the same, `interpret` (1543 instructions) among them. `just arc-check`: 162 of 162 names, the loop at 60 mod 64 in the `-enable-testing` build and 52 in the product's. The matrices: no fallback on the Mac or the iPhone; frames missed in the `stw` ring rows (the Mac 4, 12 and 5 of 1200, the iPhone 5, 6 and 14), one iPhone `mainload` row under `young=stw` (2) and the `hog` rows.
