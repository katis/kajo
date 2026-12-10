# 92. The iPhone's speed on `walk`, parts 2 and 3: a helper for native sends to primitives

2026-12-09 and 10. Built by a build agent from the brief's "Parts 2 and 3
as revised after part 1" (`docs/modules/iphone-walk.md`, which now has
"Part 2 as built" and "Part 3 as measured"), verified by the main session
while the owner was away. Start bcd0ac4. Final code commit 36da6c1; the
core tier ran on edb56fd, whose difference from 36da6c1 is the doc alone.
Raw files are under `~/kajo-scratch/iphone-walk/` and are named relative
to it.

## Not met, said first

- **On the iPhone `walk` is still not faster than interpreted.** By the
  rule's D3 it is now "no slower": 1.015 and 1.027 of interpreted in the
  two after-blocks of the cooled pass, against bounds of 1.045 and 1.080;
  the two before-blocks read 1.087 and 1.094, "slower"
  (`part3/d3-iphone-cool.txt`). Cycles after are 0.982 and 0.984 of the
  interpreter's at 0.96 of its clock: what is left is the clock.
- **No iPhone block stayed at "nominal".** Each block of the cooled pass
  started there and warmed to "fair" or "serious" inside it. The first
  pass, run hot after the tier's matrix, is kept as a row
  (`part3/d3-first.txt`: 1.090, 1.021, 1.007, 1.062).
- **Native `walk` still executes 1.13 of the interpreter's instructions**
  (30.36e9 against 26.85e9 on the Mac; 1.26 before).
- **Step 3 is not built.** The early answer in `nativeContinue` read
  0.983 in time and 0.968 in instructions on `walk`; the rule's S3 asks
  for time under 1 - s, so by P1 it is not built.
- **The bound's control was not the start.** Step 1's prototype put the
  token's refresh (a store in `nativeContinue`) into every arm, the
  control too, and that store cost `st-closures` a third of its cycles.
  The bound's `st-closures` rows are against an inflated control; `walk`
  was not affected. The real build's first run under the rule found it
  (`st-closures` 1.325, COSTS, `part2/step2/real/table-1.md`) and 36da6c1
  removed every access of the token in `nativeContinue`. Why one load and
  one compare cost a quarter of that kernel's cycles at equal
  instructions is not established.
- **Two ways out of the helper are shown at a hook, not inside a
  primitive:** a primitive that parks, and a stop that retires the
  caller's unit.
- **No test steps a Process through primitive 158 against the token.**
  The native kernel tests and the late check, which step, pass.
- **The broken variants are by hand**; each traps or answers wrong.
- **After a stop the early answer is off until the worker's next native
  entry.** The agent removed the refresh and did not measure what that
  leaves. The main session's run of `walk` under `--young stw` (32
  stops): 2 124 596 of 62 918 668 helper calls took `nativeContinue`,
  3.4 percent; with no stop, none (`verify/walk/runs.txt`). A slice ends
  in the driver, so the loss is bounded by a slice.
- **The rule's final table was measured on the working tree**, ending 17
  s before the final code commit (19:57:22 to 20:06:26; the commit is
  20:06:43). The main session ran `walk` on the commit: 30 362 688 228
  instructions against the start's 33 830 361 120, 0.8975, the same
  checksum. The tier's gates and the device rows ran on the commit.
- **`k_prim`'s first and last instructions were not read.** It holds an
  ordinary call, so under Cranelift it pays a prologue on every call.

## What was built

**Step 0, decision 90's two items, each with its forcing test first.**
- `doesNotUnderstand` holds its handler in `Worker.primitiveMethod`
  across the Message's two allocations and reads it back after. On the
  start the interpreter's run read `freed=true answer=@1`, 3 of 3; on the
  head both engines read `freed=false answer=7`, 3 of 3
  (`part2/step0/`). The word is free there: an activation primitive
  (the `perform:` family) returns before `primitiveSend` sets it.
- The seam `VM.forwardMethods` gives `becomeForward` the stop's roots and
  refuses a method a frame runs (`processRunning`, the redefine
  primitive's rule; `VM.lastForwardRefusal`). On the start both tests
  trapped at `ObjectMemory.swift:206`, 3 of 3.

**Step 2, the helper (arm H of the bound).**
- A primitive method's native activation puts its primitive number and
  argc into the words it was given and tail-calls the shared `k_prim`,
  which calls the interface's new slot 14 (VT_PRIM, `nativePrimitive`).
  That runs the VM's own `primitiveSend`, unchanged, so every rule of a
  primitive is the interpreter's.
- A primitive method with no native code is run the same way from
  VT_SEND_SLOW, and `k_send_rest` takes the answer "go on".
- The activation primitives 80 to 89 keep VT_INVOKE.
- No code was added at any send site. The product module's text went
  from 3 448 660 to 3 435 092 bytes, so the size ceiling does not move.
- **The early answer.** On a plain success in the same frame the helper
  answers "go on" with no `nativeContinue`, when the worker's token says
  no stop and no step came since the frame was checked. The token is
  `Worker.goOn` (`NativeGoOn`, the worker's last field): `stops` is
  bumped in `noteEpoch`, in primitive 158 and at the standalone
  interpreter's pauses; `checked` is taken only at the driver's native
  entry. Unbinding and retirement happen only in stops and a step begins
  only through primitive 158.
- The interface version is 3 and the facts version 2 (`ACT_PRIM_FIRST`,
  `ACT_PRIM_LAST`), so every older module is refused at bind
  (`aModuleOfInterfaceVersion2IsRefused`).
- Counters on the run line and `kajo test`'s native line:
  `nativePrimCalls`, `nativePrimGoOn`, `nativeSendSlowPrims`,
  `nativeSendSlowGoOn`, `nativePrimAfterStop`, `nativePrimOther`.

## What was measured

**The rule on the real build** (`part2/step2/real/table.md`; C and C2 the
start, s = 0.0298):

| kernel | ms over C | instructions | cycles |
|---|--:|--:|--:|
| walk | 0.950 | 0.898 | 0.951 |
| sends | 0.906 | 0.905 | 0.904 |
| alloc | 0.955 | 0.946 | 0.956 |
| closures | 0.887 | 0.914 | 0.891 |
| st-closures | 1.010 | 1.000 | 1.003 |
| the kernel's tests | 0.999 | 0.993 | 0.995 |

No kernel costs and none is near. Geometric mean 0.973, 0.969 without
its largest gain. `scripts/native-sends.txt` is unchanged.

**The bound** (`part2/step1/table.md`), on `walk` over its control: H
0.950 in time and 0.899 in instructions; a lean copy of `primitiveSend`
(Hl) 0.885 and 0.763; the early answer in `nativeContinue` (E) 0.983 and
0.968. None moves the kernel's tests (0.995 to 1.000).

**The devices** (D1 to D5; before, after, after, before; `walk` native
over interpreted):

| device | ms | instructions | cycles | clock |
|---|---|---|---|---|
| iPhone 13 Pro, cooled pass | 1.087 / 1.015 / 1.027 / 1.094 | 1.259 / 1.130 / 1.130 / 1.259 | 1.038 / 0.982 / 0.984 / 1.038 | 0.952 / 0.963 / 0.960 / 0.951 |
| iPad Pro, all "nominal" | 0.951 / 0.892 / 0.893 / 0.954 | 1.260 / 1.130 / 1.130 / 1.260 | 0.951 / 0.891 / 0.893 / 0.952 | 1.000 / 0.996 / 0.996 / 1.000 |

The iPad's slow mode came in one native launch a block and in no
interpreted one; the verdict is the same over the fast mode alone. The
repository's own shell is back on both devices (`part3/restore.txt`).

## The bar

- Core tier `failed=0` in 8934 s on edb56fd, 21 gates, every one
  `leftover=0` (`part2/check/gates.log`; 8958 s before). `swift-test-load`
  569 s (538), `tsan-load` 2847 s (2959), `test-release` 207 s (222),
  `soak` 326 s (272), `linux` 988 s (967). VM shard 577 tests (563), the
  compiler shard 183, the tools 39. No sanitizer report, every fuzzer
  `build=ok`, no THIN or PAST margin.
- The matrices: no fallback, no unknown row. The oracle ring rows missed
  7, 6 and 7 frames on the Mac and 4, 1 and 6 on the iPhone.
- The tier's A/B: no row costs. `arith`, `ivars` and `st-ivars` at 1
  worker, near on the slow side in both of decision 90's A/Bs, read
  0.988, 0.990 and 0.989 here at equal instructions.
- By hand, all after the final code commit: `arc-check` (162 of 162
  names), the three native gates, `native-late`, `seeded`, `model-check`,
  `ios-check`, `apps`; the disassembly diff (`compared=403 same=364
  differ=39 unpaired=8`, with `interpret`, `primitiveSend`,
  `nativeInvoke` and `nativeContinue` the same); the Linux pieces (583
  tests); the new suites under the loaded sanitizer (`loops_alive=12/12
  reports=0`).
- The main session, on the head (`verify/`): the new suites, 18 tests,
  rc 0; the broken variant `goOnIgnoresStops` traps at
  `NativeRetirement.swift:55`; the handler's broken variant reads
  `freed=true answer=@1`; `walk` as above; the bar's columns over both
  matrices.

## Found by the main session's reading, not fixed

- **`markedSend` (`ObjectModel/Frames.swift`) has the shape step 0 closed
  in `doesNotUnderstand`:** it looks up the `doesNotUnderstand:` handler
  and makes the Message with two allocations, and nothing holds the
  handler meanwhile. Not shown by a test.
- The three direct stores of `seenEpoch` after a primitive's own stop
  (`LiveClasses.swift`, `ObjectModelPrimitives.swift`,
  `InstancePrimitives.swift`) do not hide a stop from the token: the
  epoch advances only at a stop's release, which `stopWorld` has already
  noted. Read, and no fault.

## Decided by the main session; the owner may reverse each

1. The lean helper (Hl, a split of `primitiveSend` into the call and its
   after-part) is not built now. It and the early answer in
   `nativeContinue` (E, bounded again against a true start) are levers of
   the next module's part 1, which reads them on real Smalltalk code
   before either is built. The agent recommended Hl as a module of its
   own.
2. `markedSend`'s handler gets the hold as step 0 of the next core
   module, with a forcing test first.
3. The step through primitive 158 against the token gets a test in the
   same step 0.

## For the owner, not blocking

1. The return helper (decision 83's question 1, "not now", to be decided
   again with the iPhone work): the product module from 1.51 to 1.32 of
   the old C product's text, for 1.5 percent by the geometric mean and 5
   to 7 percent on `fib`. Recommended: no. Nothing here changes its
   numbers, and the module is 0.4 percent smaller than before.

## Not verified

- Why a load and a compare in `nativeContinue` cost `st-closures` a
  quarter of its cycles.
- The helper on Linux beyond the gate's kernels and tests.
- Whether a prompt stands on the mini's screen from part 1's two lldb
  launches. The agent of parts 2 and 3 reported none.
- The device rows' raw files beyond the verdict files and tables.

## Found, not this module's

- `st-closures` on the Mac is very sensitive to the code of
  `nativeContinue`.
- The iPhone goes from "nominal" to "serious" within about three minutes
  of launches.

## Corrected 2026-12-10

The lean helper (Hl) was recorded here with a ceiling of 0.885 on `walk`
and kept as a lever of the next module. That ceiling was read on `walk`
alone. In the next module's part 1 the same form trapped in the kernel's
tests in every launch (rc 133 and 138); a form that checks sp, fp and
hdr reads 0.987 on `walk` and costs the kernel's tests 2 percent
(decision 93). It is not a lever as recorded.
