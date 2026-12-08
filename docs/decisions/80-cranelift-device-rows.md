# Cranelift's code on the devices: by the rule the speed does not stand; the Linux trial works

Decision 79's answer 3 (the owner, 2026-12-07: "go with your
recommendations for the questions and proceed"): the Release module's part
1, the device rows alone. Built and measured by the main session the same
day. The brief and the rule are `docs/modules/cranelift-release.md`,
copied with their time (15:30:33) and committed (9e539f1) before a row
ran; the results are `experiments/cranelift-device/RESULTS.md`. Nothing
under `Sources/`, `apps/`, `kernel/`, `tools/` or `Tests/` is committed.
No gate ran: the diff is an experiment's files and docs.

## Not met and not verified, said first

- **The rule's speed clause reads "does not stand" on both devices.** It
  is the premise of decision 78's answer 2 (Release code with Cranelift),
  measured where a Release app has no other native code.
- No 8-worker row, no scenario matrix, no Sample app on a device.
- The iPhone ran at "serious" for a third of block 1 and two thirds of
  block 2; the rotation gave every arm the same states and the blocks
  agree.
- The lowering is `--full`: the product's subset and size levers are not
  in it, so its size is `--full`'s.
- Why the iPhone pays for the cold function's table jump and the iPad
  does not is read from cycles against instructions.
- The devices are left with the experiment's shell installed.

## What was measured

Arms in one bundle so the rows interleave: I interpreted, P the product's
module, C `kajo aot --full` with Xcode's clang at `-O2`, K the Cranelift
lowering as an iOS object, C again. Twelve kernels (nine kasm, three
Smalltalk), 1 worker, one kernel a launch, three runs with the order
rotated, 180 rows a block.

- **Correct**: every K row `ok=1`, the interpreter's send count,
  `native=loaded`, on both devices, in every block.
- **K over C**, geometric mean: iPhone 1.105 and 1.118 (two blocks), iPad
  1.044. C against itself: 0.966 to 1.047 on the iPhone, 0.996 to 1.009 on
  the iPad. Nine kernels of twelve are within 0.97 to 1.12 on both.
- **K over P** (what ships): 1.067 and 1.078 on the iPhone, 1.023 on the
  iPad; K is faster than P on five or six kernels.
- **What fails the clause**: `floats` at 1.081, 1.083 (iPhone) and 1.088
  (iPad) of the interpreter, where clang's module is 0.88 to 0.93; `walk`
  at 1.055 and 1.044 on the iPhone, where the product's own module is
  1.077; `st:closures` at 1.339 and 1.370 of clang's on the iPhone (1.056
  on the iPad).
- **Size**: a kernel image's module 11.80 MB under K, 13.92 under C, 2.30
  under P.
- **After the rows, labelled so**: a hot function after every special
  send and every instruction the VM runs takes `st:closures` on the iPhone
  from 1.37 to 1.12 (the cycles from 1.44 to 1.12 of clang's); it moves
  `floats` by 3 percent, makes `walk` on the iPad worse in its one block
  (0.99 to 1.15) and adds 18 percent of text.
- **The Linux gate's container**: the Rust library cross-built on the Mac
  and mounted; `kajo` builds with it in the gate's image with no network
  and runs five kernels on code compiled in the process, the checksums
  right. Tried and working.

## Decided

Nothing new. The rule's verdict is recorded as it reads; whether decision
78's answer 2 stands is the owner's (question 1).

## Found, and not this record's

- `floats` gains little from native code in any form: every operation is
  the VM's special send. An inline SmallFloat path in generated code, as
  the interpreter has since the third review's small fixes, would help
  both producers.
- The product's own module is slower than the interpreter on `walk` on the
  iPhone (1.077), in rows that exist since AOT 2.
- Cranelift's lowering already runs on Linux arm64 in the process.

## Open questions

1. Does "Cranelift for Release too" stand? The rows: about 4 percent on
   the iPad and 11 on the iPhone behind clang at the same configuration, 2
   and 7 behind what ships, and one kind of code (every operation a slow
   path) slower than interpreted. Recommended: keep clang for Release for
   now. Do not retire the C generator on these rows; build the lowering's
   slow-path shape and an inline SmallFloat path for the tier first, read
   the devices again with the same rule, and decide then.
2. If the answer is to go on with Cranelift for Release regardless: is the
   bar for retiring the C generator this record's rule (recommended yes,
   unchanged), so that "does not stand" has to become "stands" on both
   devices first?
3. The tier's core module (binding while workers run, development images
   on macOS): briefed next, with its model first? Recommended: yes. It
   does not depend on question 1.

## The owner's answers

2026-12-07, question 1: "go with cranelift for release". Against the
recommendation (keep clang for Release for now). Decision 78's answer 2
stands with the device rows known: Release code is emitted with Cranelift
and the C generator is retired, at about 4 percent on the iPad and 11 on
the iPhone behind clang at the same configuration, with `floats` slower
than interpreted until the lowering changes. Questions 2 and 3 are open.

2026-12-07, with decision 81's questions ("go with recommended for all for
now"): question 2 as recommended, this record's rule is the bar for
retiring the C generator. Question 3 is superseded by decision 81's answer
2: the Release module's part 3 is briefed before the tier's core module.

## Corrected (decision 81, 2026-12-07)

"`st:closures` is an iPhone result" is wrong. The Mac shows 1.39 to 1.51
of the C producer's time on the same kernel (the native golden gate's
runs in part 2); the first experiment's Mac rows did not hold the
Smalltalk kernels. It is the iPad that does not show it. The device rows
themselves stand.

## Replaced (decision 82's answers, 2026-12-08)

Question 2's answer (this record's rule is the bar for retiring the C
generator) is replaced by the owner: the C generator is removed without
it, and the iPhone's speed is later work. The rows and the rule's reading
of them stand as measured.
