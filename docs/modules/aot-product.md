# AOT 2: the product

*Status, 2026-12-08:* the C generator this module describes was removed in the Release module's part 5 (`docs/modules/cranelift-release-part-5.md`); the lowering over Cranelift is the one producer of native code since. The text below is not rewritten.

Status: part 1 measured and parts 2 to 4 built 2026-11-15 (see As built); briefed 2026-11-15 (the owner's "let's do AOT 2 after interning"
of the same day; the choices of 2026-11-11: C as the generator's output,
Xcode's clang on Apple platforms, Zig only when a non-Apple target
exists). Follows AOT 1 (`docs/modules/aot.md`, ADR 0015) and module 11b
(`docs/modules/distribution.md`).

## What it is

AOT 1 built the native engine: `kajo aot` turns an image's methods into
C, the VM binds a compiled module method by method, and the interpreter
stays whole beside it. Only the shells use it, through a signed dylib per
image and a launch argument. This module makes it a property of an app a
developer builds: a generated app's Release build generates the C of its
sealed image, compiles it with the developer's Xcode, links it into the
app and binds it at launch. Debug builds stay interpreted.

Size comes first. The kernel image's module is 13.4 MB of text at `-O2`
against a Release app binary of about 2 MB, so before anything is wired
into a build the module measures what the size can be brought down to and
what each step costs in speed.

## What is known (AOT 1, measured on the mini, dcb6075)

- The kernel image: 3276 methods in 2573 groups, 42 MB of C in 19 files,
  13.7 s at `-O2` on ten cores, 13.4 MB of text, bound in 5.1 to 5.4 ms,
  none declined. The development image 16.9 MB; the 2000-class image
  26.5 MB and 24 ms. `-Os` is 7 percent slower on fib and `arith` and
  under 1 percent smaller.
- A group has an activation, a hot resume function per resume point
  (entry, after each send and each `value`, backward-jump targets) and a
  cold function holding the whole method once. Every send carries the
  method-cache probe inline. The code is not deduplicated across hot
  regions.
- Speed against the interpreter at 1 worker: fib 3.43, `sends` 1.79,
  `st-sends` 4.71, `arith` 9.76, `ivars` 4.43, `storeheavy` 3.58, `alloc`
  1.36, `st-closures` 2.51.
- A module is refused whole on a wrong layout hash or version, and a
  method whose content hash does not match runs interpreted.
- A generated app (11b) links four prebuilt static xcframeworks and its
  image phase (`scripts/build-images.sh`, generated) runs the prebuilt
  `kajo` and compiles nothing (0.12 s). A Release image is sealed: its
  methods cannot change, so every method can stay bound.

Check these before building on them.

## Starting positions (measure, then decide; say where one was wrong)

1. **Size levers**, each measured alone and then together on the kernel
   image, the Sample's sealed image and the 2000-class image, as text
   bytes, compile seconds and the eight kernels' speed against full
   `-O2`:
   a. `-Oz` with the machine outliner, and `-Os`, per file.
   b. No hot resume functions: the cold function only (every pc enters
      it), and the middle forms (hot entry only; hot entry and
      backward-jump targets).
   c. The send sequence out of line: one shared probe-and-call helper per
      arity instead of the inline cache probe at every site.
   d. Shared slow-path tails (the `special`, `fail`, `poll_send` call
      sequences) as one cold block per function or one helper.
   e. Identical functions folded at link (`-Wl,-dead_strip`, ICF where
      the linker has it) and identical groups merged by the generator.
   f. A subset: only the methods a profile or a static rule names
      (methods with a backward jump or sent from one; no accessors; a
      size cap per method) are compiled and the rest run interpreted.
      The engine already runs both in one program; say what the kernels
      and the comparison's programs lose at each cut.
   Bound each lever with the cheapest build that shows its ceiling before
   building it properly (the lesson: bound an optimization with a
   cheating build first).
2. **Where the C is compiled.** A script phase that runs `kajo aot` and
   `clang` itself into one static library per platform and architecture,
   cached by the image's hash and the flags, with the link naming the
   library; against generated C files as sources of the target. The
   number of files changes with the image, and Xcode's index and
   sandboxed script phases have rules of their own: try each shape in
   Debug and Release, for the Mac, the iPhone and the simulator, before
   the generator writes it (the lesson: a pin is what the build system
   can resolve).
3. **How the app finds the module.** The descriptor `kajo_native_module`
   linked into the app binary and found by `KajoApp` at launch (a symbol
   the link keeps, looked up in the main image only), against an explicit
   argument from the generated `App.swift`. No `dlopen` of a file: the
   module is code of the signed binary.
4. **The layout hash across the boundary.** The prebuilt frameworks are
   built by `dist.sh` and the C by the developer's clang later; the hash
   covers every offset the C reads. Show that a module generated by the
   checkout's `kajo` binds against the same checkout's frameworks on all
   three slices, and what a developer sees when it does not (a stale
   library after a Kajo update): a refusal with its reason at launch, the
   app running interpreted, never a crash.
5. **Compile time.** 13.7 s on the mini's ten cores for the kernel alone;
   a developer's Release build pays it once per image change. Measure the
   Sample's from clean and again unchanged (the cache must make it about
   zero), on the Mac target and the iOS target.

## Parts

Part 1, measure, nothing wired: the levers' table above on three images,
with the speed of each configuration on the eight kernels and the
comparison's five programs at 1 and 8 workers, checksums equal. Decide
the product's configuration by a rule stated before the numbers are read:
the smallest configuration that keeps the geometric mean of the eight
kernels at 0.9 or more of full `-O2`; say what that is and what the next
smaller and next faster ones are. If no configuration brings the Sample's
module under the size of the rest of the app's binary, say so plainly;
that is a result for the owner, not a failure of the module.

Part 2, the generator's side: whatever part 1 kept, as options of
`kajo aot` with the default the rule chose, the content and layout hashes
covering every option that changes what a method's code assumes, the
broken variants of AOT 1 still failing, and the native gates
(`native-golden`, `native-kernel-test`, `native-cc`) run in the product's
configuration as well as full `-O2`.

Part 3, the app's build: `kajo new` gains the native module in Release
(opt-in by a flag of `kajo new` and a setting in the generated project
that turns it on or off without regenerating; the default is the owner's
question), the generated `build-images.sh` or a script beside it
generating, compiling, caching and linking as part 2 of the starting
positions decided, for macOS arm64, iOS arm64 and the arm64 simulator.
`dist.sh` carries what the build needs (the bundled `kajo` already links
the generator; say what else). The fixture under
`Tests/KajoCompilerTests/Fixtures/app-project` and its byte-for-byte test
change in the same commit. Debug builds are unchanged: no C, no module.

Part 4, the checks: `new-check.sh` asserts on the Release binaries with
the module on that the descriptor is present, that a launch reports
methods bound N of N and 0 declined (a line the launch report prints),
that no symbol of `KajoAOT`, `KajoDev`, `KajoAppDevelopment`,
`KajoCompiler` or `KajoShellCore` is in it (the generator never ships in
an app), with a positive control; and with the module off that the
binary is what it was. A stale or foreign module is a test: refused with
its reason, the app runs interpreted.

Part 5, measured from a dmg-made Sample on the Mac, the iPhone and the
iPad, Release with the module on against off, back to back in both orders
on the devices: binary size and the app bundle's, the Release build from
clean and unchanged, cold launch to first frame (five each), the bind
time, `kajo-bench` fib, sends and alloc, the scenario matrix's bar columns
if the Sample can run a scenario (else say so), and the kernel's tests
through the Sample's engine if there is a way to run them (else the
shells' `native=1` rows stand for it; say so).

## Tests

Before the code they test where that is possible: the generator's
options (a method compiled under each kept lever answers what the
interpreter answers: the golden kernels, the kernel's tests bound, the
random programs natively in every configuration at the product's
setting), the cache (unchanged image: nothing compiled; changed image or
flags: rebuilt; a truncated library: rebuilt, never linked), the
refusals of part 4, the generator's fixture. A subset build's interpreted
methods and native methods call each other in the random programs. The
kasm fuzzer's generator mode (`KAJO_FUZZ_AOT=1`) runs once with the
product's options and the run is quoted.

## The bar

- Part 1's table, the rule's choice, and the Sample's Release binary with
  the module on at a size the doc states beside the module-off size.
- Every native gate passes in the product's configuration; the kernel's
  tests 249 of 249 bound with 0 declined (or, for a subset, the declined
  count equal to the subset's complement and named).
- A generated app's Release build with the module on builds from clean
  with 0 warnings for the Mac, the iPhone and the simulator, launches,
  binds, and passes `new-check`; with it off it is byte for byte what
  11b built, or the difference is named.
- On both devices the Release Sample with the module on reaches its first
  frame within 20 ms of the module-off build and misses no more frames.
- `interpret` identical instruction for instruction, the aligned A/B of
  the interpreter within noise, `just arc-check` passing.
- The core tier through `just check <base>` on the final code commit.

## Rules of the house that bind here

- The generator never links into an app; "not in the release build" is
  checked on the linked binary by symbol.
- Nothing is downloaded or installed; Xcode's clang is the one the
  developer has. No Xcode component downloads.
- Signing and notarization are the owner's; `dist.sh` is run without a
  notary profile and the dmg is the unsigned-dev one. No `v0.2` tag, no
  upload.
- A changed gate script is run once on its own before the gate run; a
  generated project's shape is tried in both configurations before the
  generator writes it.
- Device runs and gates never at the same time; a before and after on a
  device is run in both orders with the thermal state on each line.
- Size numbers are of linked, stripped binaries (`size -m`, the file on
  disk and the app bundle), never of object files alone.

## Not in this module

Zig and any non-Apple target. The optimizer (guarded direct calls,
inlining across sends, a receiver-class profile: AOT 3). Inline
allocation, `at:put:`, `size`, `class`, `perform:` and Float arithmetic
in generated code, unless part 1 shows one of them is a size win. Native
code in Debug builds. Intel and x86_64 simulator slices. Dead-method
stripping of a sealed image (its own module if part 1's subset numbers
argue for it). The release itself.

## Deliverables

The doc's "As built" (part 1's tables and the decision, each starting
position and where it was wrong, the build's shape with the files a
generated project gains, the checks, part 5's tables, the gates,
deviations, not done, open questions with recommendations), ADR 0015's
Built (AOT 2) note, the generator's fixture, `new-check` and `dist.sh`
as changed.

## Open questions (build the recommended option; decisions only)

1. Native code in a Release build: opt-in (recommended until the owner
   has read part 1's sizes) or on by default.
2. The size rule: 0.9 of full speed (recommended) or the smallest
   configuration whatever it costs.
3. A subset by static rule if part 1 shows it is the only lever that
   reaches the app's own size: built (recommended only then) or left for
   AOT 3's profile.
4. The module's place: in the app binary (recommended) or a framework of
   the app's own.

## As built

Built 2026-11-15 on the Mac mini (M2 Pro, 12 cores), swift.org 6.4.2 first
on PATH for the Swift, Xcode 27.2's clang 21 (`xcrun clang`, the compiler a
developer has) for every C compile of part 1, from 4127bb8. Raw files are in
`~/kajo-scratch/aot-product/` (named below as `part1/...` and so on).

### Part 1: the levers, measured

**How.** Each configuration is a set of `kajo aot` options and a C flag
(`part1/configs.txt`, `part1/configs2.txt`). Sizes (`scripts/size.sh`,
`part1/sizes.txt`): the image's C generated, compiled with 12 parallel
`xcrun clang <flag> -c`, linked with a stub `main` that references
`kajo_native_module` into an executable, `strip -x`, then `size -m` (the
`__text` section) and the file's bytes (code, the per-pc tables in
`__TEXT,__const`, the descriptor and resume tables in `__DATA_CONST`: what
an app gains). Compile seconds are the wall and CPU (user+sys) of the 12
parallel compiles. Speed (`scripts/speed-build.sh`, `scripts/speed-run.sh`,
`part1/speed.txt`): one release `kajo` built aligned
(`-enable-testing`, `-align-all-nofallthru-blocks=5 -align-loops=32`) runs
every configuration; each configuration's modules (the six kasm kernels,
`st-sends`, `st-closures` and the comparison's five Smalltalk programs, each
over the kernel image) are compiled with the configuration's flag plus
`-mllvm -align-all-nofallthru-blocks=5 -falign-loops=32` into dylibs and
bound with `--native`; five interleaved rounds (every configuration
innermost), 1 and 8 workers, `--slice-ms 0`; checksums equal to full
`-O2`'s in every run (`checksum mismatches: none`). Thermal state per run:
1957 nominal and 1423 fair (the mini sat at fair through much of the
afternoon; every configuration saw both, interleaved).

The rule was written before any speed number was read (`part1/rule.txt`,
13:02:58): the smallest stripped stub binary of the Sample's sealed image
whose 1-worker geometric mean over the eight kernels is at least 0.9 of
full `-O2` (8 workers at least 0.85).

**Sizes** (MB, 10^6 bytes; `sample methods (excluded)`: methods generated and
those a subset leaves to the interpreter; images: the kernel image, the
Sample's sealed image (`kajo build-image --release kernel <fixture>/src`), and
the 2000-class image as AOT 1 built it: kernel, tools, the shells' Smalltalk,
devsession and 1806 generated classes of 11 methods):

| cfg | kernel text MB | kernel file MB | kernel compile s (CPU s) | sample text MB | sample file MB | sample compile s (CPU s) | dev2000 text MB | dev2000 file MB | dev2000 compile s (CPU s) | sample methods (excluded) |
|---|---|---|---|---|---|---|---|---|---|---|
| o2 | 12.59 | 14.02 | 9.7 (90.8) | 12.62 | 14.06 | 11.4 (90.7) | 25.24 | 28.48 | 20.2 (219.8) | 3290 (0) |
| os | 12.49 | 13.93 | 9.9 (91.0) | 12.52 | 13.96 | 11.6 (90.3) | 25.10 | 28.35 | 20.3 (219.2) | 3290 (0) |
| oz | 5.90 | 7.30 | 9.0 (83.4) | 5.91 | 7.32 | 10.5 (82.7) | 12.94 | 16.13 | 19.5 (211.4) | 3290 (0) |
| o2out | 7.37 | 8.77 | 10.3 (96.5) | 7.39 | 8.79 | 12.3 (95.9) | 14.86 | 18.03 | 21.4 (230.3) | 3290 (0) |
| hotel | 7.59 | 8.95 | 6.3 (56.6) | 7.61 | 8.98 | 7.1 (56.7) | 18.52 | 21.66 | 15.1 (164.2) | 3290 (0) |
| hote | 7.38 | 8.75 | 6.0 (55.2) | 7.40 | 8.77 | 7.0 (54.9) | 18.28 | 21.43 | 15.0 (161.9) | 3290 (0) |
| hotn | 6.15 | 7.49 | 5.0 (47.0) | 6.16 | 7.51 | 6.1 (46.9) | 13.68 | 16.76 | 11.3 (122.2) | 3290 (0) |
| sendh | 5.64 | 7.02 | 5.1 (45.6) | 5.65 | 7.03 | 5.7 (45.6) | 15.92 | 19.09 | 14.5 (155.9) | 3290 (0) |
| tails | 12.63 | 14.07 | 9.1 (84.5) | 12.66 | 14.09 | 10.7 (83.7) | 25.49 | 28.74 | 19.3 (207.0) | 3290 (0) |
| subl | 2.82 | 3.18 | 9.1 (17.2) | 2.82 | 3.18 | 8.2 (16.7) | 3.20 | 3.59 | 9.5 (19.3) | 330 (2960) |
| subc | 4.78 | 5.35 | 6.4 (29.5) | 4.78 | 5.35 | 5.6 (29.6) | 5.45 | 6.09 | 5.8 (33.8) | 1048 (2242) |
| subcna | 4.76 | 5.31 | 6.4 (29.4) | 4.76 | 5.31 | 5.5 (29.5) | 5.43 | 6.06 | 5.8 (33.5) | 949 (2341) |
| sendh-oz | 3.26 | 4.61 | 4.9 (44.5) | 3.27 | 4.63 | 5.5 (44.3) | 9.00 | 12.11 | 14.6 (158.5) | 3290 (0) |
| hotn-oz | 3.00 | 4.34 | 4.6 (41.9) | 3.01 | 4.34 | 5.4 (41.8) | 7.00 | 10.04 | 10.9 (116.9) | 3290 (0) |
| hotel-sendh | 3.66 | 4.99 | 3.3 (29.3) | 3.67 | 5.00 | 3.6 (29.2) | 13.27 | 16.36 | 11.8 (126.8) | 3290 (0) |
| hote-sendh | 3.54 | 4.87 | 3.1 (28.3) | 3.55 | 4.89 | 3.5 (28.1) | 13.14 | 16.23 | 11.8 (125.6) | 3290 (0) |
| hotn-sendh | 3.06 | 4.37 | 2.7 (24.4) | 3.07 | 4.37 | 3.1 (24.2) | 9.55 | 12.56 | 8.7 (91.2) | 3290 (0) |
| hotn-sendh-o2out | 2.04 | 3.32 | 2.8 (25.5) | 2.04 | 3.34 | 3.3 (25.4) | 5.55 | 8.52 | 9.1 (96.3) | 3290 (0) |
| hotel-sendh-oz | 2.15 | 3.45 | 3.2 (28.2) | 2.15 | 3.47 | 3.4 (28.1) | 7.45 | 10.48 | 12.4 (132.1) | 3290 (0) |
| hote-sendh-oz | 2.08 | 3.39 | 3.1 (27.3) | 2.08 | 3.39 | 3.3 (27.1) | 7.36 | 10.40 | 12.4 (131.7) | 3290 (0) |
| hotn-sendh-oz | 1.81 | 3.10 | 2.7 (23.2) | 1.81 | 3.10 | 2.9 (23.4) | 5.21 | 8.19 | 9.0 (94.5) | 3290 (0) |
| all-oz | 1.75 | 3.04 | 2.4 (21.8) | 1.76 | 3.05 | 2.7 (21.5) | 4.85 | 7.79 | 8.7 (91.6) | 3290 (0) |
| subc-hns-oz | 0.72 | 1.23 | 1.6 (8.0) | 0.72 | 1.23 | 1.5 (8.0) | 0.84 | 1.41 | 1.6 (9.3) | 1048 (2242) |
| subl-hns-oz | 0.40 | 0.73 | 2.2 (4.3) | 0.40 | 0.73 | 2.1 (4.3) | 0.46 | 0.81 | 2.4 (5.0) | 330 (2960) |
| ozno | 10.97 | 12.41 | 8.3 (77.6) | 10.99 | 12.44 | 9.8 (77.3) | 23.07 | 26.32 | 18.4 (199.5) | 3290 (0) |
| ozno-sendh | 5.22 | 6.60 | 4.6 (41.8) | 5.23 | 6.62 | 5.2 (41.8) | 15.33 | 18.51 | 13.9 (149.6) | 3290 (0) |
| ozno-hotel-sendh | 3.36 | 4.69 | 3.0 (26.8) | 3.36 | 4.70 | 3.3 (26.6) | 12.86 | 15.96 | 11.4 (121.3) | 3290 (0) |
| coldmin | 9.74 | 11.18 | 10.1 (93.8) | 9.76 | 11.19 | 11.8 (93.5) | 20.30 | 23.54 | 23.8 (262.4) | 3290 (0) |
| coldmin-noout | 11.79 | 13.23 | 9.8 (91.7) | 11.82 | 13.27 | 11.5 (91.7) | 24.18 | 27.44 | 23.6 (258.0) | 3290 (0) |
| coldmin-sendh | 4.75 | 6.11 | 5.8 (52.4) | 4.76 | 6.13 | 6.4 (52.2) | 13.41 | 16.56 | 18.6 (204.1) | 3290 (0) |
| coldmin-hotel-sendh | 2.77 | 4.08 | 4.1 (35.9) | 2.77 | 4.10 | 4.3 (35.7) | 10.76 | 13.85 | 15.8 (173.7) | 3290 (0) |
| subc-sendh | 2.44 | 2.98 | 3.5 (16.6) | 2.44 | 2.98 | 3.1 (16.7) | 2.81 | 3.43 | 3.3 (19.2) | 1048 (2242) |
| subc-hotel-sendh | 1.55 | 2.07 | 2.1 (10.8) | 1.55 | 2.07 | 2.0 (10.8) | 1.80 | 2.40 | 2.1 (12.5) | 1048 (2242) |
| subc-hote-sendh | 1.44 | 1.95 | 1.9 (9.9) | 1.44 | 1.95 | 1.8 (9.9) | 1.67 | 2.25 | 2.0 (11.5) | 1048 (2242) |
| subc-hotn-sendh | 1.22 | 1.74 | 1.6 (8.5) | 1.22 | 1.74 | 1.6 (8.5) | 1.42 | 2.00 | 1.7 (9.8) | 1048 (2242) |
| subc-coldmin-sendh | 2.05 | 2.59 | 3.8 (18.4) | 2.05 | 2.59 | 3.4 (18.6) | 2.37 | 2.99 | 3.6 (21.3) | 1048 (2242) |
| subc-coldmin-hotel-sendh | 1.17 | 1.69 | 2.4 (12.5) | 1.17 | 1.69 | 2.3 (12.5) | 1.36 | 1.94 | 2.4 (14.5) | 1048 (2242) |
| subcna-sendh | 2.41 | 2.95 | 3.5 (16.5) | 2.41 | 2.95 | 3.1 (16.6) | 2.79 | 3.40 | 3.3 (19.1) | 949 (2341) |

**Speed at one worker** (median full `-O2` ms / median configuration ms,
above 1 faster; `p-` the comparison's programs over the kernel image):

| cfg | fib | sends | st-sends | arith | ivars | storeheavy | alloc | st-closures | geomean 8 | p-fib | p-dispatch | p-binarytrees | p-collections | p-arith | geomean 5 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| o2 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | **1.000** | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | **1.000** |
| os | 0.918 | 1.009 | 0.987 | 0.924 | 0.994 | 0.996 | 0.999 | 0.991 | **0.977** | 0.940 | 1.003 | 0.999 | 0.997 | 0.941 | **0.976** |
| hotel | 0.851 | 0.961 | 0.906 | 0.793 | 0.992 | 0.998 | 0.964 | 0.963 | **0.926** | 0.846 | 0.910 | 0.966 | 0.963 | 0.994 | **0.934** |
| hote | 0.844 | 0.958 | 0.895 | 0.801 | 0.998 | 0.998 | 0.960 | 0.969 | **0.925** | 0.846 | 0.912 | 0.954 | 0.967 | 0.999 | **0.934** |
| hotn | 0.707 | 0.952 | 0.864 | 0.790 | 0.991 | 1.000 | 0.942 | 0.946 | **0.893** | 0.713 | 0.878 | 0.944 | 0.955 | 0.671 | **0.823** |
| sendh | 0.853 | 0.952 | 0.944 | 0.997 | 0.992 | 0.996 | 0.977 | 0.994 | **0.962** | 0.853 | 0.957 | 0.970 | 0.995 | 1.001 | **0.953** |
| tails | 0.992 | 1.004 | 0.980 | 0.991 | 1.000 | 0.998 | 1.004 | 0.997 | **0.996** | 1.003 | 0.996 | 1.009 | 1.003 | 1.000 | **1.002** |
| subc | 1.006 | 1.005 | 0.995 | 0.990 | 0.995 | 0.999 | 0.999 | 0.989 | **0.997** | 0.999 | 1.004 | 0.998 | 0.874 | 0.957 | **0.965** |
| subcna | 1.000 | 0.996 | 0.983 | 0.999 | 0.991 | 1.000 | 1.002 | 0.994 | **0.996** | 1.000 | 1.004 | 0.994 | 0.808 | 0.956 | **0.949** |
| hotel-sendh | 0.767 | 0.908 | 0.837 | 0.794 | 0.997 | 1.000 | 0.928 | 0.969 | **0.896** | 0.768 | 0.847 | 0.924 | 0.958 | 0.999 | **0.895** |
| hote-sendh | 0.768 | 0.909 | 0.839 | 0.801 | 0.995 | 0.999 | 0.927 | 0.963 | **0.896** | 0.768 | 0.848 | 0.929 | 0.962 | 1.000 | **0.897** |
| hotn-sendh | 0.651 | 0.907 | 0.807 | 0.799 | 0.992 | 1.001 | 0.899 | 0.953 | **0.868** | 0.689 | 0.817 | 0.903 | 0.948 | 0.670 | **0.797** |
| ozno | 0.852 | 0.984 | 0.872 | 0.720 | 0.560 | 0.514 | 0.935 | 0.947 | **0.778** | 0.854 | 0.885 | 0.941 | 0.980 | 0.751 | **0.878** |
| ozno-sendh | 0.854 | 0.944 | 0.926 | 0.720 | 0.559 | 0.514 | 0.932 | 0.948 | **0.780** | 0.853 | 0.938 | 0.955 | 0.975 | 0.751 | **0.890** |
| ozno-hotel-sendh | 0.762 | 0.908 | 0.822 | 0.739 | 0.551 | 0.514 | 0.887 | 0.919 | **0.747** | 0.767 | 0.836 | 0.904 | 0.948 | 0.749 | **0.837** |
| coldmin | 1.001 | 0.999 | 0.996 | 1.000 | 0.993 | 0.998 | 0.998 | 0.992 | **0.997** | 0.999 | 1.000 | 1.001 | 0.996 | 1.000 | **0.999** |
| coldmin-noout | 0.985 | 1.005 | 0.982 | 0.981 | 0.994 | 0.998 | 0.996 | 0.992 | **0.992** | 0.999 | 1.000 | 0.999 | 1.003 | 0.997 | **1.000** |
| coldmin-sendh | 0.853 | 0.955 | 0.946 | 0.988 | 0.994 | 0.997 | 0.976 | 0.993 | **0.962** | 0.851 | 0.957 | 0.984 | 0.987 | 1.000 | **0.954** |
| coldmin-hotel-sendh | 0.588 | 0.846 | 0.552 | 0.406 | 0.992 | 0.997 | 0.850 | 0.850 | **0.729** | 0.626 | 0.586 | 0.844 | 0.811 | 0.999 | **0.758** |
| subc-sendh | 0.851 | 0.950 | 0.939 | 0.998 | 0.993 | 0.998 | 0.977 | 0.994 | **0.961** | 0.853 | 0.957 | 0.981 | 0.872 | 0.958 | **0.922** |
| subc-hotel-sendh | 0.765 | 0.900 | 0.838 | 0.797 | 0.995 | 0.998 | 0.920 | 0.963 | **0.893** | 0.770 | 0.847 | 0.925 | 0.851 | 0.955 | **0.867** |
| subc-hote-sendh | 0.766 | 0.909 | 0.838 | 0.788 | 0.996 | 0.996 | 0.918 | 0.963 | **0.893** | 0.771 | 0.849 | 0.924 | 0.848 | 0.672 | **0.808** |
| subc-hotn-sendh | 0.649 | 0.901 | 0.806 | 0.795 | 0.991 | 1.000 | 0.900 | 0.948 | **0.866** | 0.690 | 0.817 | 0.900 | 0.845 | 0.670 | **0.779** |
| subc-coldmin-sendh | 0.855 | 0.955 | 0.946 | 0.985 | 0.993 | 0.997 | 0.975 | 0.997 | **0.962** | 0.856 | 0.960 | 0.982 | 0.867 | 0.956 | **0.923** |
| subc-coldmin-hotel-sendh | 0.588 | 0.845 | 0.490 | 0.407 | 0.992 | 0.996 | 0.854 | 0.767 | **0.709** | 0.577 | 0.614 | 0.837 | 0.721 | 0.955 | **0.728** |
| subcna-sendh | 0.858 | 0.943 | 0.940 | 0.982 | 0.991 | 0.999 | 0.977 | 0.990 | **0.959** | 0.855 | 0.952 | 0.984 | 0.804 | 0.955 | **0.907** |

**At eight workers:**

| cfg | fib | sends | st-sends | arith | ivars | storeheavy | alloc | st-closures | geomean 8 | p-fib | p-dispatch | p-binarytrees | p-collections | p-arith | geomean 5 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| o2 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | **1.000** | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | **1.000** |
| os | 0.920 | 0.987 | 1.003 | 0.949 | 1.000 | 0.999 | 1.022 | 0.968 | **0.980** | 0.944 | 1.004 | 0.997 | 1.002 | 0.959 | **0.981** |
| hotel | 0.838 | 0.953 | 0.908 | 0.778 | 0.994 | 1.000 | 0.986 | 0.977 | **0.926** | 0.846 | 0.919 | 0.959 | 0.977 | 1.003 | **0.939** |
| hote | 0.847 | 0.942 | 0.908 | 0.781 | 1.000 | 0.994 | 1.000 | 0.973 | **0.927** | 0.848 | 0.887 | 0.956 | 0.976 | 0.974 | **0.927** |
| hotn | 0.697 | 0.949 | 0.874 | 0.778 | 0.996 | 0.996 | 0.981 | 0.914 | **0.892** | 0.712 | 0.884 | 0.943 | 0.970 | 0.561 | **0.798** |
| sendh | 0.839 | 0.919 | 0.952 | 1.000 | 0.917 | 0.999 | 0.991 | 1.008 | **0.951** | 0.853 | 0.960 | 0.960 | 0.997 | 1.004 | **0.953** |
| tails | 0.990 | 0.984 | 0.992 | 1.000 | 0.980 | 0.997 | 1.050 | 0.973 | **0.995** | 1.002 | 0.939 | 0.982 | 1.005 | 0.963 | **0.978** |
| subc | 1.002 | 0.963 | 0.977 | 0.886 | 0.982 | 0.978 | 1.014 | 0.960 | **0.969** | 1.005 | 0.997 | 0.986 | 0.913 | 0.971 | **0.974** |
| subcna | 1.006 | 0.951 | 0.997 | 1.000 | 0.998 | 0.948 | 1.026 | 0.989 | **0.989** | 1.011 | 1.012 | 0.983 | 0.857 | 0.970 | **0.965** |
| hotel-sendh | 0.759 | 0.849 | 0.738 | 0.781 | 0.996 | 0.944 | 0.968 | 0.944 | **0.867** | 0.768 | 0.855 | 0.920 | 0.971 | 1.004 | **0.899** |
| hote-sendh | 0.770 | 0.900 | 0.846 | 0.776 | 0.998 | 0.991 | 0.950 | 0.969 | **0.896** | 0.766 | 0.797 | 0.907 | 0.971 | 0.961 | **0.876** |
| hotn-sendh | 0.642 | 0.878 | 0.810 | 0.781 | 0.996 | 0.992 | 0.959 | 0.941 | **0.866** | 0.689 | 0.825 | 0.905 | 0.971 | 0.560 | **0.775** |
| ozno | 0.830 | 0.974 | 0.882 | 0.703 | 0.535 | 0.499 | 0.968 | 0.910 | **0.766** | 0.853 | 0.890 | 0.939 | 0.992 | 0.766 | **0.885** |
| ozno-sendh | 0.856 | 0.895 | 0.937 | 0.686 | 0.545 | 0.499 | 0.980 | 0.952 | **0.771** | 0.848 | 0.939 | 0.937 | 0.986 | 0.743 | **0.886** |
| ozno-hotel-sendh | 0.763 | 0.893 | 0.835 | 0.729 | 0.555 | 0.503 | 0.956 | 0.897 | **0.749** | 0.766 | 0.803 | 0.904 | 0.961 | 0.766 | **0.836** |
| coldmin | 1.004 | 0.988 | 0.997 | 1.000 | 1.000 | 1.000 | 1.013 | 0.990 | **0.999** | 0.981 | 0.997 | 0.977 | 1.008 | 1.005 | **0.994** |
| coldmin-noout | 0.979 | 0.986 | 0.997 | 1.000 | 1.000 | 1.001 | 1.023 | 1.004 | **0.999** | 0.991 | 1.004 | 0.973 | 1.004 | 0.964 | **0.987** |
| coldmin-sendh | 0.830 | 0.906 | 0.952 | 0.988 | 0.905 | 0.917 | 1.001 | 0.965 | **0.931** | 0.844 | 0.910 | 0.956 | 1.003 | 1.003 | **0.941** |
| coldmin-hotel-sendh | 0.584 | 0.838 | 0.557 | 0.397 | 0.998 | 0.904 | 0.919 | 0.858 | **0.726** | 0.629 | 0.593 | 0.878 | 0.875 | 1.004 | **0.779** |
| subc-sendh | 0.856 | 0.945 | 0.949 | 1.000 | 0.998 | 0.973 | 1.020 | 0.998 | **0.966** | 0.845 | 0.963 | 0.951 | 0.912 | 0.963 | **0.926** |
| subc-hotel-sendh | 0.761 | 0.891 | 0.842 | 0.778 | 0.991 | 0.996 | 0.950 | 0.938 | **0.889** | 0.765 | 0.829 | 0.907 | 0.895 | 0.922 | **0.861** |
| subc-hote-sendh | 0.767 | 0.855 | 0.844 | 0.778 | 0.998 | 0.996 | 0.979 | 0.973 | **0.894** | 0.761 | 0.837 | 0.906 | 0.891 | 0.564 | **0.781** |
| subc-hotn-sendh | 0.649 | 0.901 | 0.817 | 0.778 | 0.996 | 0.988 | 0.952 | 0.915 | **0.867** | 0.688 | 0.830 | 0.890 | 0.890 | 0.558 | **0.759** |
| subc-coldmin-sendh | 0.847 | 0.953 | 0.952 | 1.000 | 0.998 | 0.987 | 0.992 | 0.978 | **0.962** | 0.841 | 0.965 | 0.945 | 0.908 | 0.906 | **0.912** |
| subc-coldmin-hotel-sendh | 0.585 | 0.839 | 0.494 | 0.395 | 0.943 | 0.987 | 0.932 | 0.774 | **0.710** | 0.579 | 0.586 | 0.868 | 0.801 | 0.972 | **0.745** |
| subcna-sendh | 0.856 | 0.895 | 0.940 | 0.913 | 0.998 | 0.992 | 0.997 | 0.966 | **0.943** | 0.842 | 0.959 | 0.953 | 0.856 | 0.971 | **0.914** |

**The machine outliner's configurations** (`-Oz`, `-O2` with
`-enable-machine-outliner=always`, and every combination with them; and the
`loops` subset) were 0.3 to 0.6 of full `-O2` in round one
(`part1/speed-round1-partial.txt`), so they were moved to a run of their own
(`part1/speed-out.txt`), stopped by hand after its first round's one-worker
kernels and part of the programs to keep the afternoon: every run of them is
0.3 to 0.65 of `-O2`:

| cfg | fib | sends | st-sends | arith | ivars | storeheavy | alloc | st-closures | geomean 8 | p-fib | p-dispatch | p-binarytrees | p-collections | p-arith | geomean 5 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| o2 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | **1.000** | 1.000 | 1.000 | 1.000 | - | - | **1.000** |
| oz | 0.378 | 0.551 | 0.426 | 0.552 | 0.286 | 0.300 | 0.673 | 0.641 | **0.454** | 0.390 | 0.428 | 0.668 | - | - | **0.481** |
| o2out | 0.341 | 0.538 | 0.362 | 0.626 | 0.399 | 0.276 | 0.655 | 0.669 | **0.460** | 0.356 | 0.408 | 0.629 | - | - | **0.450** |
| subl | 0.292 | 0.330 | 0.156 | 1.006 | 0.998 | 0.998 | 0.736 | 0.319 | **0.494** | 0.278 | 0.161 | 0.700 | - | - | **0.316** |
| sendh-oz | 0.531 | 0.846 | 0.528 | 0.548 | 0.286 | 0.300 | 0.790 | 0.660 | **0.525** | 0.602 | 0.563 | 0.801 | - | - | **0.647** |
| hotn-oz | 0.288 | 0.488 | 0.356 | 0.409 | 0.296 | 0.300 | 0.604 | 0.589 | **0.399** | 0.333 | 0.373 | 0.607 | - | - | **0.422** |
| hotn-sendh-o2out | 0.404 | 0.718 | 0.438 | 0.374 | 0.285 | 0.260 | 0.722 | 0.621 | **0.446** | 0.494 | 0.452 | 0.722 | - | - | **0.544** |
| hotel-sendh-oz | 0.453 | 0.723 | 0.463 | 0.411 | 0.286 | 0.299 | 0.749 | 0.645 | **0.475** | 0.524 | 0.481 | 0.751 | - | - | **0.574** |
| hote-sendh-oz | 0.465 | 0.743 | 0.475 | 0.409 | 0.286 | 0.299 | 0.750 | 0.641 | **0.479** | 0.523 | 0.496 | 0.757 | - | - | **0.581** |
| hotn-sendh-oz | 0.399 | 0.728 | 0.439 | 0.407 | 0.286 | 0.300 | 0.725 | 0.629 | **0.461** | 0.486 | 0.440 | 0.724 | - | - | **0.537** |
| all-oz | 0.424 | 0.758 | 0.423 | 0.413 | 0.296 | 0.300 | 0.749 | 0.624 | **0.469** | 0.484 | 0.457 | - | - | - | **0.470** |
| subc-hns-oz | 0.399 | 0.717 | 0.422 | 0.410 | 0.284 | 0.300 | 0.722 | 0.574 | **0.452** | 0.398 | 0.472 | - | - | - | **0.434** |
| subl-hns-oz | 0.292 | 0.317 | 0.135 | 0.408 | 0.290 | 0.297 | 0.736 | 0.309 | **0.316** | 0.280 | 0.135 | - | - | - | **0.194** |

**What each lever does.**

- (a) `-Os` is 1 percent smaller and 2 percent slower: nothing. `-Oz` halves
  the code (12.62 to 5.91 MB on the Sample) and runs at 0.45 to 0.47; the
  halving and the loss are the machine outliner's (`-O2` with the outliner
  always on: 7.39 MB at 0.46; `-Oz` with it never: 10.99 MB at 0.78). The
  outliner turns the repeated flush, slow-path and send sequences into calls
  inside the hot paths (`ivars` and `storeheavy` at 0.30). Per function
  (`--cold-minsize`: the cold function `minsize, cold`, the hot ones at
  `-O2`) is free (0.997) but saves only 2.9 MB of 12.6: the hot functions are
  the bulk.
- (b) The hot resume functions: entry and loop targets only 8.98 MB at
  0.926, entry only 8.77 at 0.925, none 7.51 at 0.893. The cold function's
  `switch` per return costs `fib` 15 to 30 percent and `p-arith` (whose
  loop resumes after a send) 33 percent with no hot functions.
- (c) The send helper (`--send-helper`): 12.62 to 7.03 MB at 0.962; `fib`
  pays 15 percent (one more direct branch and the operands unpacked from two
  words per send), the send-free kernels nothing. The largest single lever
  that keeps speed.
- (d) Shared tails (`--shared-tails`): nothing at `-O2` (clang already
  merges the tails it can) and 1 percent at `-Oz`. Not kept.
- (e) The linker: `-dead_strip` and `-no_deduplicate` change nothing
  (`part1/sizes-probe.txt`: every function is reachable from the tables, and
  ld-prime folds no identical function here). Generator-side merging of
  identical groups already happens by content hash; identical functions
  across groups were not built (no linker evidence that any exist in
  number).
- (f) The subset by static rule: `loops` (330 of 3290 methods) is 3.18 MB but
  costs `fib` 3.4 times and `st-sends` 6 times (every call from a loop into a
  method without one switches engines); `callees` (methods with a loop, their
  blocks, and every method whose selector a loop method sends: 1048 of 3290)
  is 5.35 MB at 0.997 on the kernels and 0.965 on the programs, of which
  `collections` loses 13 percent (library code reached through sends the rule
  does not follow); `no-accessors` changes 0.04 MB. On the 2000-class image
  the generated classes have no loops, so it keeps 6.09 MB of 28.48.

**The rule's choice: `--subset callees --cold-minsize --send-helper` at
`-O2`.** The Sample's module 2.59 MB stripped (2.05 MB of code), against 14.06
at full `-O2`; 0.962 of full `-O2` on the eight kernels at one worker and
0.962 at eight, 0.923 and 0.912 on the programs; compile 3.4 s on 12 cores
(18.6 s of CPU) against 11.4 (90.7).
- Next smaller: `--subset callees --hot entry-loops --send-helper`, 2.07 MB at
  0.893 (fails the bar by 0.007; `fib` 0.765, `arith` 0.797).
- Next faster: `--subset callees` alone, 5.35 MB at 0.997; without a subset,
  `--cold-minsize --send-helper` 6.13 MB at 0.962 (the same kernels' speed
  as the choice, every method generated, `collections` 0.987 against 0.867).

**Against the app's own binary.** The Sample's Release binary without a
module is about 2.1 MB on the Mac and 2.0 on iOS (module 11b). No
configuration that meets the bar brings the module under it: the choice is
2.59 MB, about 1.2 times the rest of the app, so a Release app with the
module is about 2.2 times the size without it (the measured binaries are in
part 4). The only configurations under 2.1 MB are the subset with fewer hot
functions (0.86 to 0.89) or the outliner (0.3 to 0.5). This is a result for
the owner, not a failure: open question 2.

**Where the brief was wrong or short.**
- "`-Oz` with the machine outliner" is not a size lever for this code: it is
  the one large size lever and it costs half the speed; the outliner
  undoes the generator's straight-line paths.
- Shared slow-path tails and link-time folding find nothing: clang already
  merges the tails and ld-prime finds no identical functions to fold.
- The brief's levers miss the per-pc tables: `RX` (i32) and `DP` (i16) for
  every bytecode byte plus 16 bytes per resume point and 56 per group are
  0.54 MB of the chosen 2.59 (1.29 MB of the 3.10 of `--hot none
  --send-helper -Oz`, 3 MB of the 2000-class image's 8). Narrower tables
  (an i16 resume offset per group and an i8 depth) would halve them; that
  changes what the VM reads (the format version) and was not built (not
  done, open question 5).
- The subset was meant as the last resort; measured, it is the one lever
  that costs the kernels nothing, because a static rule of loops and their
  callees is what a benchmark exercises. Real apps reach library code
  through paths the rule does not follow (`collections` 0.87): it is the
  subset's cost to watch.

### Part 2: the generator's side

- **Options of `kajo aot`** (`AOTOptions.parse`, `Sources/KajoAOT/Generator.swift`,
  shared by the CLI and the tests' `KAJO_AOT_OPTIONS`): `--hot
  all|entry-loops|entry|none` (default `all`), `--[no-]send-helper` (default
  on: `k_send`, one shared tail-called helper per module holding the poll,
  the count, the cache probe, the native activation and the VM's send),
  `--[no-]shared-tails` (default off), `--[no-]cold-minsize` (default on:
  `__attribute__((minsize, cold))` on every group's cold function), `--subset
  loops|callees[,no-accessors][,max=<bytes>]` and `--no-subset` (default
  `callees`), `--full` (AOT 1's configuration: every hot function, sends and
  tails inline, every method). The defaults are the rule's choice; C at
  `-O2` is the build's part (`scripts/build-native.sh`, `native-check.sh`).
  `kajo aot` prints `options=` and `excluded=` on its line and names the
  subset's complement in `<dir>/excluded.txt` (2242 names for the Sample).
- **The hashes: unchanged, on purpose.** No lever changes what the VM reads
  of a module (the descriptor, `KGroup`, `KResume`, `RX`/`DP`, the interface
  table) or what a method's code assumes of the VM: they change which
  functions a module has, where a send's probe sits and which methods have a
  group. A method left out by a subset has no group of its hash and is
  unbound by no match, AOT 1's path for a changed method. So the content
  hash, the layout hash and `FORMAT_VERSION` are AOT 1's; nothing under
  `Sources/KajoVM/Native/` that the layout hash covers changed. What did
  change there: `NativeMethodInfo.selector` (the subset rule reads it; the
  generated code does not) and `NativeModule.linkedInMainImage()` (part 3).
- **Counted, not declined.** A subset's methods are `excluded`, not
  `declined`: the descriptor's `methodsDeclined` stays 0 and its
  `methodsGenerated` is the subset; at bind every generated method binds and
  so does every method of equal content (the Sample: 1048 generated, 1433 of
  3290 bound, 1857 interpreted).
- **The native gates in both configurations.** `scripts/native-check.sh`
  runs each mode twice, the product's (`kajo aot` defaults, `-O2`) and the
  full one (`--full`, `-O2`; `NATIVE_CONFIGS` picks one). Product: the
  golden kernels at their checksums with the interpreter's send counts, every
  generated method bound and no more left unbound than the subset excluded;
  the kernel tests 249 of 249 with 1433 of 3285 methods bound (1048
  generated, 0 declined) and the tools' 295 of 295 with 1656 of 4089; the
  C for macOS and iOS with 0 warnings under `-Wall -Wextra -Werror`. Full:
  as AOT 1 (3285 of 3285, 4089 of 4089). `part2/native-golden.txt` (205 s),
  `native-kernel-test.txt` (69 s), `native-cc.txt` (36 s).
- **The broken variants still fail** in the product's configuration with
  every method generated: `theBrokenVariantsFailInTheProductsConfiguration`
  (the helper's uncounted sends seen by the drift detector, an operand left
  in a local across a backward jump's poll answering wrong).
- **Tests** (`Tests/KajoVMTests/Native/AOTProductTests.swift`):
  `everyLeverAnswersWhatTheInterpreterAnswers` (12 configurations: `--full`,
  the defaults, each hot form, the helper, shared tails, cold minsize, three
  subsets, all levers at once; the answer and the interpreter's send count),
  `theBrokenVariantsFailInTheProductsConfiguration`,
  `aSubsetsLeftOutMethodsRunInterpretedBesideTheGeneratedOnes` (bound equals
  generated, unbound equals excluded, engine switches both ways, 0
  declined), `theOptionsParseAndRefuse`, `noModuleIsLinkedIntoTheTestProcess`.
  The suite's own native modules (`NativeTest.options`) use the product's
  code shape with every method generated (`--no-subset`: the suite counts
  bound methods); `KAJO_AOT_OPTIONS` changes that. The random programs:
  `randomProgramsAgreeWithTheirModelNatively` and
  `randomProgramsResumeAcrossEngines` pass in the product's code shape (23
  configurations at 100 seeds and 6 modes both ways, 252 s,
  `part2/random-product.log`) and, with `KAJO_AOT_OPTIONS="--subset
  callees"`, the subset's interpreted and native methods calling each other
  in all 23 configurations (124 s, `part2/random-subset2.log`; the first
  subset run failed only the harness's "every method bound" assertion, made
  subset-aware in `RandomPrograms.swift`, `part2/random-subset.log`).
- **The kasm fuzzer's generator mode with the product's options**
  (`KAJO_FUZZ_AOT=1 scripts/fuzz.sh kasm 300`): the first run stopped in 51 s
  on the fuzz target's own precondition (`methods + declined > 0`), false
  under a subset that leaves every method of a small image to the
  interpreter; the target now asserts `methods + declined + excluded ==
  infos` (`Sources/fuzz-kasm/FuzzKasm.swift`). Again: "libFuzzer build: ok",
  959 727 runs in 301 s, no crash (`part2/fuzz-kasm-aot.txt`,
  `part2/fuzz-kasm-aot-first.txt`).

### Part 3: the app's build

**The shape (starting position 2): a script phase and a static library,
tried before the generator wrote it.** A generated project gains:

- `scripts/build-native.sh`, run as a pre-build script phase of both
  targets. With `CONFIGURATION=Release` and the project's `KAJO_NATIVE=YES` it
  makes the release image (`build-images.sh --image-only Release`, the same
  cached `app-release.img` the post-build phase bundles), runs the checkout's
  `Prebuilt/bin/kajo aot --subset callees --cold-minsize --send-helper`,
  compiles every file with `xcrun --sdk $PLATFORM_NAME clang -target
  <arch>-apple-$LLVM_TARGET_TRIPLE_OS_VERSION$LLVM_TARGET_TRIPLE_SUFFIX -O2`
  in parallel, archives them with `libtool -static` (one per arch, `lipo`
  when more than one), and keeps the library in
  `.build/kajo/native/<key>/libkajo_native.a`, `<key>` the SHA-256 of the
  image, `kajo`, the clang's version line, the options, the flags, the
  platform, the archs and the target; a `stamp` beside it holds the library's
  SHA-256, written last. `.build/kajo/native/$PLATFORM_NAME/libkajo_native.a`
  links to the current key's library. Debug, or `KAJO_NATIVE=NO`: the link is
  removed and nothing runs.
- `project.yml`: the base settings `KAJO_NATIVE: NO` (`YES` with `kajo new
  --native`), `KAJO_NATIVE_LDFLAGS_YES: -Wl,-force_load,$(PROJECT_DIR)/.build/kajo/native/$(PLATFORM_NAME)/libkajo_native.a`
  and `KAJO_NATIVE_LDFLAGS_NO: ""`; each target's Release `OTHER_LDFLAGS`
  adds `$(KAJO_NATIVE_LDFLAGS_$(KAJO_NATIVE))`; the pre-build phase declares
  the library as its output file. The setting turns the module on or off
  without generating the project again (new-check passes `KAJO_NATIVE=YES`
  to `xcodebuild`).
- `build-images.sh` gains `--image-only <config>`.

What the trial found before the generator was final (`part3/new-check1.txt`):
Xcode plans a `-force_load` file as an input of the link and fails a
clean build ("Build input file cannot be found") unless a script phase
declares it as an output, so the phase lists it; and a library named only by
a flag is not a dependency Xcode tracks for a relink, so when the library is
not the one the product was linked with (a `linked` stamp beside the link),
the script removes the product's executable and the link runs again. The
other shape, generated C files as sources of the target, was not tried: the
number of files follows the image, and a source list fixed at generation
time cannot follow it (a deviation: tried by reasoning only).

**How the app finds the module (starting position 3): a section, not a
symbol.** The generator adds `__attribute__((used,
section("__DATA_CONST,__kajo_native"))) static const KModule *const
kajo_native_ref = &kajo_native_module;` to the tables file;
`NativeModule.linkedInMainImage()` (KajoVM, 5 `unsafe` lines) reads that
section of the main executable with `getsectiondata` and answers its
descriptor, or nil. `-force_load` takes every member of the library, `used`
keeps the section (and through it the whole module) under dead stripping,
and no symbol lookup survives or fails a strip. `KajoApplication.start` sets
`Headless.Options.native` from it and prints one line after the VM starts
(`native=bound methods=… bound=… unbound=… generated=… declined=… groups=…
bind_ms=…`, or `native=refused reason="…" (the image runs interpreted)`);
`ShellVM.nativeBindReport` and `nativeGenerated` are the host surface's.
The explicit argument from `App.swift` was not built: the Swift would have
to name a C symbol that exists only with the module on.

**`dist.sh` carries nothing new**: the bundled `Prebuilt/bin/kajo` already
links the generator, and the C compiler is the developer's Xcode. The
checkout new-check builds (`dist.sh checkout`, 161 s) served every build
below.

### Part 4: the checks (`scripts/new-check.sh`)

On the Release builds with the module off as before (the release checks
now also require 0 `KajoAOT` symbols) and then, with `KAJO_NATIVE=YES`:

- the Mac, the iPhone and the simulator Release binaries carry the
  `__kajo_native` section, the off binaries do not (each other's positive
  control), and every release symbol and string check holds with
  `KajoAOT=0`;
- the Mac app is launched and prints `native=bound methods=3290 bound=1433
  unbound=1857 generated=1048 declined=0 groups=888 bind_ms=5.263`
  (bound at least generated, bound plus unbound the image's methods, 0
  declined);
- an unchanged second build generates nothing (`generated_in_build=0`, 1 s);
- a library truncated to 1000 bytes fails its stamp, is built again and the
  launch binds;
- a stale library (the same module with another layout hash, stamped as
  whole, as an earlier Kajo would have left it) is linked, and the launch
  prints `native=refused reason="its layout hash is not this VM's build" (the
  image runs interpreted)`;

`part3/new-check2.txt`: `new-check: ok`, every build 0 warnings.

**Sizes from new-check** (unstripped Release binaries as Xcode builds them;
the symbol table is part of it): Mac 2 196 384 bytes off, 5 044 976 on (app
8 736 KiB off, 11 516 on); iPhone 2 085 960 off, 4 927 576 on (8 616 and 11
392 KiB); simulator 4 967 560 on.

**Measured by hand on the Sample made with `kajo new --native` from a
checkout `dist.sh checkout` built (`part3/`):**

- The layout hash across the boundary (starting position 4): the module
  generated by the checkout's `Prebuilt/bin/kajo` binds against the same
  checkout's prebuilt frameworks on the Mac (the launch above) and on the
  iOS Simulator slice (an iPhone 17 simulator already on the machine, booted,
  the Release simulator app installed, launched with `simctl launch
  --console-pty`, then uninstalled and the simulator shut down):
  `native=bound methods=3290 bound=1433 unbound=1857 generated=1048
  declined=0 groups=888 bind_ms=5.752` (`part3/sim-launch.txt`). The iPhone
  slice is part 5's (a device launch). A stale module: refused with its
  reason, interpreted, never a crash (part 4).
- Compile time (starting position 5), the build phase by hand
  (`part3/compile-times.txt`, image already built): from clean 4.15 s
  (macOS), 3.74 s (iOS), 4.20 s (simulator) on the mini's 12 cores;
  unchanged 0.11 s each; the library 4.0 MB of objects. The whole Release
  build with the module from clean: 10 s on the Mac, 7 s for the simulator
  (`part3/build-macos.log`, `build-sim.log`), 0 warnings.
- Size, stripped (`strip -x`, `part3/sizes-mac.txt`): the Mac Release binary
  1 697 936 bytes off and 4 239 920 on (`__text` 1 246 244 and 3 275 728);
  the module adds 2.54 MB, 1.5 times the rest of the app; the app bundle 8
  736 KiB off, 11 516 KiB on (the image 6.6 MB of either).
- With the module off, the Release binary is not byte for byte 11b's: KajoApp
  gained `nativeBindLine` and the section lookup, KajoVM `linkedInMainImage`
  and two `ShellVM` accessors (the prebuilt frameworks changed); the
  project's link is the same, `KAJO_NATIVE_LDFLAGS_NO` being empty, and the
  pre-build phase does nothing in that case.

### Interpreter and gates of this sitting

- `interpret` identical instruction for instruction against 4127bb8 (1816
  lines each, only `adrp` page numbers differ: `ab/interpret-diff.txt`);
  `just arc-check` passes (`part2/arc-check.txt`); the aligned A/B against
  4127bb8 (`ab/table.md`, 325 s) 1.000 to 1.002 at one worker and 0.969 to
  1.026 at eight, instruction ratios 0.993 to 1.000, checksums the same.
- Fast checks on the code: `just ios-check` 16 s, 0 warnings; `just apps` 134
  s, both shells 0 warnings; `native-check.sh golden|kernel-test|cc` (both
  configurations) 205, 69 and 36 s; `new-check` passed
  (`part3/new-check2.txt`); the new tests and `AppProjectTests`
  (`part2/tests2.log`); the random programs (`part2/random*.log`); the kasm
  fuzzer's generator mode (`part2/fuzz-kasm-aot.txt`).
- New `unsafe`: 5 lines in `NativeBinding.swift` (`linkedInMainImage`).

### The core tier

`KAJO_CHECK_OUT=~/kajo-scratch/aot-product/check just check 4127bb8` on the
final code commit 1f7828f (swift.org 6.4.2 and swiftly's clang first on PATH,
as `stall-tests/check/env.txt`): every gate passed in 11 307 s.

```
2026-11-15 16:06:52 1f7828f end clean-build rc=0 20s
2026-11-15 16:20:37 1f7828f end swift-test-load rc=0 825s
2026-11-15 17:09:21 1f7828f end tsan rc=0 2924s
2026-11-15 18:12:11 1f7828f end tsan-load rc=0 3770s
2026-11-15 18:12:27 1f7828f end ios-check rc=0 16s
2026-11-15 18:12:35 1f7828f end arc-check rc=0 8s
2026-11-15 18:13:46 1f7828f end golden rc=0 71s
2026-11-15 18:16:24 1f7828f end native-golden rc=0 158s
2026-11-15 18:17:32 1f7828f end native-kernel-test rc=0 68s
2026-11-15 18:18:08 1f7828f end native-cc rc=0 35s
2026-11-15 18:20:10 1f7828f end test-release rc=0 122s
2026-11-15 18:20:32 1f7828f end model-check rc=0 22s
2026-11-15 18:21:34 1f7828f end soak rc=0 62s
2026-11-15 18:31:56 1f7828f end fuzz rc=0 622s
2026-11-15 18:34:02 1f7828f end apps rc=0 126s
2026-11-15 18:35:48 1f7828f end kernel-test rc=0 106s
2026-11-15 18:40:49 1f7828f end new-check rc=0 301s
2026-11-15 18:46:13 1f7828f end ab rc=0 324s
2026-11-15 18:59:59 1f7828f end matrix-mac rc=0 826s
2026-11-15 19:14:59 1f7828f end matrix-iphone rc=0 900s
2026-11-15 19:14:59 1f7828f check-tier done core failed=0 11307s
```

461 + 162 tests in every test gate (456 + 162 on c98d981: the five new
tests), ThreadSanitizer 0 reports alone and under load, the new tests'
cost within the gates' spread (`swift-test-load` 825 s against c98d981's
1058, `tsan` 2924 against 2969, `tsan-load` 3770 against 3934); the native
gates in both configurations (the product's: 1433 of 3285 kernel methods
bound, 1048 generated, 0 declined; the full one 3285 of 3285); the four
fuzzers with "libFuzzer build: ok" at 0.81 to 3.24 million runs; `new-check`
with the module's checks (the Mac launch `native=bound methods=3290
bound=1433 unbound=1857 generated=1048 declined=0`, the stale library
refused); the A/B against 4127bb8 0.997 to 1.002 at one worker and 0.995 to
1.025 at eight, instruction ratios 1.000 to 1.002; the Mac matrix 0
fallbacks in 156 rows, frames missed only in the hog rows with the budget
off; the iPhone 0 fallbacks and 4, 6 and 9 frames in the ring under
`young=stw` behind 16.3 to 19.1 ms scavenges (the oracle row's known cost;
the matrix runs interpreted, nothing under it changed), the rest 0 but the
hog with the budget off. Before it: the new suite once under ThreadSanitizer
with twelve busy loops, 5 tests, 0 reports (`part2/tsan-new.log`).

### Part 5: the Sample on the Mac, the iPhone and the iPad (in part)

Run after the core tier, nothing changed in the code. The Sample was made by
`kajo new` from a checkout `dist.sh checkout` built from 1f7828f's tree (the
`Prebuilt/` a dmg carries; no dmg was built, a deviation), twice: `--native`
and not (`part5/on`, `part5/off`); the Mac's Release builds by `xcodebuild`,
the devices' through `scripts/device.sh` (`PROJECT`, `SCHEME=Sample-iOS`,
`BUNDLE=dev.katajamaki.kajo.sample`), every launch with `kajo-launch-report`,
the devices five launches a side and then the other order
(`scripts/part5-device.sh`, `part5/iphone.txt`, `part5/ipad.txt`,
`part5/mac-launch.txt`).

| device | order | module | first frame ms median | range |
|---|---|---|--:|---|
| iphone | A | off | 114.0 | 107.6–128.4 |
| iphone | A | on | 116.1 | 112.6–127.5 |
| iphone | B | off | 110.3 | 107.4–132.3 |
| iphone | B | on | 114.7 | 113.0–128.3 |
| ipad | A | off | 242.9 | 236.5–1236.0 |
| ipad | A | on | 250.7 | 248.4–264.0 |
| ipad | B | off | 239.6 | 233.5–263.6 |
| ipad | B | on | 247.7 | 246.1–260.1 |
| mac | interleaved | off | 222.8 | 208.5–557.5 |
| mac | interleaved | on | 228.3 | 221.6–411.3 |

(The first launch after an install is the slowest on both sides: 557.5 ms
off on the Mac, 1236 ms off on the iPad.) Thermal state on every device line
0 (nominal) but the iPhone's first five (1, fair).

- **Binds on every slice**: the iPhone and the iPad print `native=bound
  methods=3290 bound=1433 unbound=1857 generated=1048 declined=0 groups=888`
  at every launch, so the layout hash of the checkout's `kajo` matches the
  prebuilt iOS frameworks; bind 5.3 to 6.1 ms on the iPhone, 8.8 to 10.0 on
  the iPad, 5.1 to 5.5 on the Mac.
- **First frame within 20 ms: met** on both devices in both orders and on the
  Mac (medians: iPhone 110.3 and 114.0 off against 114.7 and 116.1 on; iPad
  239.6 and 242.9 off against 247.7 and 250.7 on, the module's 9 ms bind
  being most of the 8 ms; Mac 222.8 against 228.3).
- **Sizes on the devices** (as installed, unstripped): the iOS Release
  binary 2 109 248 bytes off and 4 956 384 on, the app 8 696 KiB and 11 480.
- **Not measured** (said plainly): frames missed (the Sample's launch report
  counts no frames; the bar's "misses no more frames" is open); `kajo-bench`
  (it runs a kasm kernel in the app's VM, whose methods are not the image's,
  so the module binds none of them: a native `kajo-bench` would need a module
  of that kernel); the scenario matrix (the Sample runs no scenario); the
  kernel's tests through the Sample's engine (no way to run them in the
  Sample; the shells' `native=1` rows of AOT 1 and the gates' native
  kernel tests stand for it); the Release build's times on the devices'
  side (Mac numbers in part 3).

### Deviations

- Part 1's outliner configurations (`-Oz`, `-O2` with the outliner and
  their combinations, and the `loops` subset) were measured for one round
  of their one-worker kernels and part of the programs, not five, and the
  first speed run was stopped after its first round (`speed-round1-partial.txt`)
  to split them out: every one of their runs is 0.3 to 0.65 of `-O2`.
- Two levers the brief did not list were measured and one is in the
  product: `--cold-minsize` (lever a per function) and the combinations with
  `-Oz` without the outliner.
- The C of part 1 was compiled with Xcode's clang 21 (the developer's), AOT
  1's tables with swift.org's; the speed modules with the alignment flags of
  an A/B (`-mllvm -align-all-nofallthru-blocks=5 -falign-loops=32`), the size
  modules without.
- The test suite's own native modules use the product's code shape with
  every method generated (`--no-subset`), because the suite counts bound
  methods; the subset runs under `KAJO_AOT_OPTIONS="--subset callees"` (the
  random programs) and in its own tests and the native gates.
- Generated C files as sources of the target (the brief's second shape) were
  not tried in Xcode: their number follows the image.
- `new-check` launches the Mac Release app (a window for about a second) to
  read its native line.

### Not done

- Part 5's frames missed, a native `kajo-bench`, the dmg itself (above).
  The core tier ran on 1f7828f (above); part 5 changed no code.
- Narrower per-pc tables (lever g, found here: 0.54 MB of the chosen 2.59).
- Pruning of `.build/kajo/native/<key>/` libraries of earlier images (each
  Release build after an image change adds one, 4 MB).
- ADR 0015's Built (AOT 2) note is written; the brief's option of a
  framework of the app's own (open question 4) was not tried.

### Open questions (the brief's, with what was measured)

1. **Native code in a Release build: opt-in (built, as recommended)**:
   `KAJO_NATIVE: NO` unless `kajo new --native`; the module adds 2.54 MB
   stripped to a 1.70 MB Mac binary (2.5 times) and makes the kernel tests 1.2
   times slower than full native through engine switches (6.1 s against 4.9;
   both 249 of 249) while the kernels run at 0.96 of full native; first frame
   within 10 ms on every device (part 5). Recommendation: keep opt-in until
   the owner has read the sizes; turning it on is one setting.
2. **The size rule: 0.9 of full speed (built, as recommended).** The rule
   chose 2.59 MB; the smallest configuration at all that is not 0.3 to 0.6
   is 1.74 MB at 0.866 (`--subset callees --hot none --send-helper`); none
   comes under the app's own 1.70 MB stripped. Recommendation: keep 0.9.
3. **The subset by static rule: built, and in the default.** It is not the
   only lever that reaches the app's size (none does at the bar), so the
   brief's recommendation was "leave it", but the rule written before the
   numbers counted it and it is the rule's choice: without it the smallest
   at the bar is `--cold-minsize --send-helper` at 6.13 MB. Its cost:
   `collections` 0.87 and engine switches on code the rule does not reach
   (14 million in one kernel-test run against 800 without). Recommendation:
   keep the subset in the default, and make AOT 3's profile its replacement;
   the alternative default without it is one flag (`--no-subset`).
4. **The module's place: in the app binary (built, as recommended)**: one
   section, no file opened, the module code of the signed binary.
5. **New: narrower per-pc tables** (a format change: `RX` as an i16 offset
   per group, `DP` as i8), about 0.27 MB of 2.59. Recommendation: build it
   with AOT 3, when the tables change anyway.

*Note of 2026-11-16:* the owner answered question 1 "on by default"
(2026-11-15), and `docs/modules/native-by-default.md` built it: `kajo new`
writes `KAJO_NATIVE: YES` (`--no-native` writes NO, `--native` is accepted),
a failed native step stops the Release build with a line naming
`KAJO_NATIVE=NO`, `build-native.sh` keeps one library per platform, and
`new-check`'s plain Release rows are the native ones. The text above
describes AOT 2 as built and is not rewritten. Part 5's open item, frames
missed with the module on, is measured there (part 1).
