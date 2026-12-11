# The main loop's place, and the hot JIT as the default (briefed 2026-12-11)

Briefed by the main session after decision 105
(`docs/decisions/105-native-tier-compile-part-3b.md`) and the owner's
answer there: "yes it should, but I do want an explanation for the
slowdown". The facts it is written from, each with a file and line, are
`~/kajo-scratch/loop-pin-hot-default/facts.md` (read at c5fd6f4).

**What it is.** Two things the owner's answer leaves to build.

- The interpreter's main loop, `interpret`, runs 1 to 3 percent slower
  in the A/B's aligned builds when its first instruction lies at 32 mod
  64 than at 0 mod 64, and nothing decides where it lies: any change to
  code linked before it moves it. This module measures what the
  product's own build pays, pins the loop's place, and adds a gate that
  fails when it moves.
- `kajo run|test --jit hot` is off by default. The owner decided it
  becomes the default for development on the Mac. This module makes it
  the default for `kajo test`, which needs no signing decision and no
  new protocol. Serving (`kajo run --protocol`) and the Mac apps are
  later parts, described at the end.

Steps 1 and 2 are a layout question, not a JIT technique: step 1
measures under a rule written before its first number, and step 2 is
decided by that rule. Step 3 is built and then measured (decision 100).
The checks are the house's: tests before the code with their broken
variants, `interpret` in the disassembly, the core tier on the final
code commit, a hand-back that says first what is not met.

## Step 0: two tests the last tier left

a. `ToolsTests.aClassDefinedIntoATagFromTheBrowserMovesWithItsTag`
   failed the last tier's `tsan-load`: the removal of its probe class
   was refused once ("the Process 203 holds ToolsTagProbe on its stack
   (DevSession>>[]): try again when it has let go"), the test asks
   once, and its wait ran out (`part3b/check-2/bundles/tsan-load.tools.txt`).
   The test asks again while the answer is that refusal, inside the
   wait it already has. First force it: a hold that keeps a Process on
   the class while the removal is asked (a seam for a run by hand), 3
   of 3 failing before and 0 of 3 after. Say which request's Process
   held the class if the forced run shows it.
b. `protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited` read
   251, 262 and 290 of its 300 s in three loaded sanitizer gates in a
   row. Print what the wait is made of, then move it from a clock on
   the whole step to a wait on what must happen (a quiet bound with its
   activity named, a ceiling with its own message), as the tools tests
   wait. The assertion stays. Evidence: a forced slow run, or the
   margin's parts in a loaded sanitizer run before and after.

## Step 1: what the product's own build pays (measured, a rule first)

What is known (decision 105): in builds made as `scripts/ab.sh` makes
them (`-enable-testing`, `-align-all-nofallthru-blocks=5`,
`-align-loops=32`) the loop at 32 mod 64 costs `sends` 3.0 percent,
`st-sends` 3.2, `storeheavy` 1.6, `arith` 1.3, `ivars` 1.0 and
`st-closures` 1.4 in cycles at equal instructions, in the head's code
and in the start's. What is not known:

- The plain release `kajo` (`swift build -c release`, the build
  `golden.sh` and `dist.sh` make) has `interpret` at `0x10003100c`, 12
  mod 64; the `-enable-testing` build of `just arc-check` has it at 44
  mod 64. The `__text` section's alignment is 4 bytes, so the loop can
  start at any of sixteen places in a line. No row says what any of
  them costs in a plain build, where the blocks inside the loop are not
  aligned either.
- Whether the A/B's own flags make the product faster or slower.
- What the frameworks' build (`xcodebuild`, whole-module, `-O`) and an
  app's final link do to the address, and whether an app's binary
  keeps the symbol.

Write the rule first (its file's time before the first row; commit it
or copy it with its time). Then, at 1 worker, the twelve kernels, five
runs with the arms' order rotated, cycles and instructions, every
launch printed before any median:

1. The plain release build of the starting commit as it is, and built
   again (the spread).
2. The same code with the loop moved by a dead function in the object
   linked before it (the last module's `padgen.py` and `build-arm.sh`
   are in `~/kajo-scratch/native-tier-compile/part3b/scripts/`), to at
   least 0, 16, 32 and 48 mod 64, each compared with its base in the
   disassembly (every checked function identical).
3. The product built with the A/B's two alignment flags and no
   `-enable-testing`, with its loop at 0 and at 32 mod 64.

The rule says beforehand what "the plain build is sensitive" means
(against arm 1's spread), and what is then chosen: the place the loop
is pinned at, and whether the product takes the A/B's flags. It has a
clause for "near" and a clause for a row on which the arms cannot
differ. If the plain build is not sensitive, the pin is for the builds
that are (the A/B's, and the product if it takes their flags).

Also read, with no measurement: `interpret`'s address and whether its
symbol is kept in the Mac shell's Release binary, in a generated app's
Release binary for macOS (through `new-check`'s products) and in
`dist.sh checkout`'s `kajo`. No device is measured in this module; say
so in the record.

## Step 2: the pin and its gate

Candidates, each one a starting position; the rule of step 1 chooses,
and a probe of twenty lines comes before any is built on:

1. `-Xllvm -align-all-functions=6` for the `KajoVM` module. Known: it
   held the six rows in an aligned build and cost `floats` 1.9 percent
   there; its size is not recorded (the loop moved 122 720 bytes).
   Unknown: whether `Package.swift` may carry it (`unsafeFlags` in a
   package the shells and `dist.sh` build as a dependency), and how the
   frameworks' xcodegen spec and the shells' specs take it.
2. The loop in a section of its own whose alignment the link sets
   (`@_section` on a function behind an experimental feature, and
   `-sectalign`), so that only `interpret` is aligned. Unknown: whether
   the toolchain takes `@_section` on a function at all, on the Mac, on
   iOS and on Linux, and that every final link (the package's `kajo`,
   `dist.sh`'s, the shells', a generated app's) can carry the flag.
3. Anything else the probe finds that aligns one function's start, or
   makes the loop's speed not depend on it.

Whatever is chosen:

- It costs no kernel more than step 1's spread at 1 worker, `floats`
  included, in the product's build and in the A/B's. A candidate that
  fails this is not chosen, whatever else it holds.
- `interpret` is the start's instruction for instruction (padding
  before it and nops are not instructions of it); every checked
  function that differs is named with its reason.
- The binary's growth is measured and said (`kajo`, and the text of a
  framework).
- **The gate.** `just arc-check` reads `interpret`'s address in a
  linked binary and fails when it is not where the pin puts it, with
  the address printed on every run. It reads the product's own build
  (plain release `kajo`), not only its `-enable-testing` build. Its
  broken variant, by hand and recorded: a dead function before the loop
  with the pin taken out fails the gate. `scripts/ab.sh` prints the
  loop's address mod 64 for both sides and marks its table when they
  differ. If an app's Release binary keeps the symbol, `new-check`
  prints the address for each Release product; whether it asserts it is
  the rule's to say.
- It reaches every build of the product, or the record says which it
  does not reach and why: the package's `kajo`, `dist.sh`'s `kajo` and
  its four frameworks, the two shells, Linux (`scripts/linux-inside.sh`;
  the Linux gate must still pass).

If no candidate passes, nothing is pinned, the gate is built as a
printed line that fails nothing, and the hand-back says so first.

## Step 3: `--jit hot` as the default of `kajo test`

Facts (`facts.md`, B): `--jit` is read in `Sources/kajo/Compile.swift`
and set nowhere else; a lowering that is not found stops `kajo` with
exit 1; a refused or full code region is a line and the run goes on
interpreted; a release image is refused; an interpreted run prints
nothing that names its engine; the package's own `kajo` finds the
lowering's library under `.build/lower/release/` and `dist.sh`'s has it
linked in.

Built:

1. `kajo test <image>` with no `--jit`, `--compile` or `--native` runs
   as `--jit hot` on macOS when the image is a development image and
   the lowering is found with a memory front of this interface.
   Otherwise it runs interpreted and says why in one line on stderr; a
   default never makes a run fail that passed interpreted. An explicit
   `--jit hot` keeps its refusals as they are.
2. `--jit off` names the interpreter, for `kajo test` and `kajo run`.
3. Every `kajo test` summary line and every `kajo run` line names the
   engine it ran in (`engine=interpreter`, `jit-hot`, `jit-all`,
   `jit-product`, `compiled`, `module`), and says when a default fell
   back and why.
4. `kajo run` without `--protocol` stays interpreted by default: the
   kernels, the goldens and the A/B measure the interpreter, and their
   scripts are not to change meaning silently. `kajo run --protocol`
   keeps its refusal of `--jit` until the part that serves.
5. On Linux the default stays the interpreter (no gate runs `--jit`
   there); say so in the usage text.
6. Every gate and script that runs `kajo test` names its engine after
   this module (`facts.md` B5 lists them: `kernel-test`, `tools-test`,
   `linux-inside.sh`, `dist.sh`, `native-check.sh`'s interpreted
   sides). A gate that means the interpreter says `--jit off`. The
   default itself is run by a gate in every tier that runs the kernel's
   tests: say what each tier gains in seconds, under a rule written
   first, as the earlier gates were placed. Starting position:
   `native-jit` joins the core tier's list, and the Smalltalk and Swift
   tiers run the kernel's and the tools' tests once more under the
   default with the build they already have.
7. The tests that start kernel tests from Swift (`runKernelTests`,
   `Headless.test`) do not read the CLI's default and are not changed.

Tests, before the code where they can fail on the start: the default
picks `jit-hot` and the line says so; with the library hidden
(`KAJO_LOWER_LIB` naming no file, or a seam of that kind) the default
falls back, says why, and every test passes; with the region refused
(`KAJO_COMPILE_REFUSE=1`) the same; a release image runs interpreted
with no line of complaint; `--jit off` runs no compile thread (the
counters say so); an explicit `--jit hot` with no library still exits
1; a debug `kajo` under the default passes the kernel's tests. The
kernel's and the tools' tests under the default at 1 and 8 workers.

Measured after it is built, reported and not a gate: the kernel's 268
tests that do not sleep and the development image's tests whole, under
`--jit off` and under the default, release and debug `kajo`, three
launches an arm interleaved, wall clock and CPU.

## The bar

`interpret` instruction for instruction the start's; every checked
function that differs named with its reason; no struct the hot path
reads through grows; the A/B's rows against the start's own spread,
read with the loop's address mod 64 on both sides (the head's rows may
differ from the start's by the pin, and the record says by how much and
why that is the pin); `scripts/native-sends.txt` unchanged; every
existing gate as it was but for the engine it now names; `just
model-check`; the seeded gate inside its budget; `just arc-check` with
its new check and its names; `check-tier-test` with a row for every
script changed; the Linux gate; `new-check` (a Release app still links
no lowering: `lowering=0`); the core tier on the final code commit.

## Not in this module

- **Serving under the JIT** (`kajo run --protocol`, the headless
  development target): the refusal in `Compile.swift:129` stays. The
  part that removes it runs the development protocol's operations
  under compiled code first (a method compiled and replaced, a class
  reshaped and removed while compiled methods of it run, a debugger
  stop, step and frames over compiled frames, an image saved), with
  the tools' tests against a serving target that compiles. It is
  briefed after this module.
- **The Mac apps.** The Kajo app, the shells and a generated app's
  Debug build make their VM in the app's process, link no lowering
  (`KajoShellCore` does not depend on `KajoAOT`; no framework holds
  it), and the dmg's app is signed hardened with no `allow-jit`
  (decision 102). What the apps carry and how they are signed is the
  owner's; the question is asked with decision 105's follow-up and
  nothing is built for it here.
- Inlining (ADR 0016), which follows this module; type records; any
  device measurement; the mechanism in the CPU below "the address";
  `--jit` on Linux as a default.

## Choices the module builds as recommended

The owner may reverse each.

1. `kajo run` without `--protocol` stays interpreted by default; only
   `kajo test` changes in this module.
2. A default that cannot compile runs interpreted with a line; it
   never fails the run.
3. The pin is chosen by the rule of step 1, and a candidate that costs
   any kernel more than the spread is not chosen.
4. The gates name their engines, and the default is run by a gate in
   every tier that runs the kernel's tests.
5. No device is measured here.
