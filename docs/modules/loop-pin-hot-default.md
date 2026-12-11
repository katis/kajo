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

## As built

Built 2026-12-11 by a build agent from 20e6b05. Work files under
`~/kajo-scratch/loop-pin-hot-default/` (named below by their path
there). Toolchain: swift.org 6.4.2 first on PATH.

### What is not met, said first

- **Nothing pins the loop.** Step 1's rule reads the product's own build
  SENSITIVE (the five places of `interpret` 1.2 to 1.9 percent apart on
  `sends`, `st-closures` and `arith`) and chooses 48 mod 64; no mechanism
  that holds 48 was found (it needs an order file in every link), and the
  two pins measured (every `KajoVM` function aligned to 64 bytes; the
  loop in a section of its own that the link aligns) each cost the
  product's build more than the spread on `arith` (1.2 and 2.6 percent)
  and `floats` (1.1 and 1.2 percent). By the rule nothing is pinned, and
  the gate is a printed line that fails nothing (`just arc-check`,
  `scripts/ab.sh`, `just new-check`).
- **The explanation the owner asked for is "where the code lies", one
  level further and no deeper.** The product's build, unaligned, moves 1
  to 2 percent on some rows when everything after `Headless.o` moves by
  4 to 100 bytes, in both directions by row; the start's own layout is
  the best of the five on `arith`, `storeheavy`, `ivars`, `st-ivars` and
  `floats`, and the worst on `sends`, `alloc` and `closures`. Which line
  or branch in the CPU is behind it is not shown (no counter below
  cycles was read).
- The A/B's own builds (`-enable-testing` and the two alignment flags)
  remain where decision 105 found them: the loop's place moves their
  interpreted rows by up to 3 percent, and nothing holds it. The A/B
  now prints both sides' places and marks the table when they differ.
### Step 0

a. The tools tag test asks for the removal again, inside the wait it
   already has, each time the browser's status is a removal refused
   because a Process holds the class ("try again when it has let go", or
   "when it has left"). The seam `KAJO_TOOLS_HOLD_CLASS=<ms>` (by hand)
   holds `ToolsTagProbe` on a Process at priority 1 while the removal is
   asked (`ToolsProbe class>>holdTagProbe:`). Forced with 5000 ms: 3 of 3
   failed on the start (quiet bound 60 s, `asks=1`, the status "the Process
   40 holds ToolsTagProbe on its stack (ToolsProbe class>>[])"), 0 of 3
   after (157 to 160 asks in 5.1 s); unforced `asks=1`. The test prints
   `tools-tags remove asks= refusals= refused: <text>`, so a refusal in a
   gate names its Process and frame. Which request's Process held the
   class in part 3b's tier is not shown: the forced run shows the hold.
   A reading, not shown: `removeTagProbe` sends `selectClass:` first,
   which asks `class.selectors`, `class.definition` and `diagnostics`,
   and the browser's refresh after each define asks `class.hierarchy`;
   each runs in a Process of its own at priority 1 beside `class.remove`,
   and `DevSession>>classHierarchy`'s block `[:c | ...]` holds each class
   on its stack in turn (15 to 27 s a reply under the loaded sanitizer).
b. The round trip's two digests (the method listing and the sources of
   five classes) are made class by class, and the target writes a
   Transcript line after each class and every 25 methods. The client
   waits with `ProtocolClient.send(_:_:quiet:ceiling:)`: activity is any
   event from the target; quiet bound 60 s (300 under the sanitizer),
   ceiling 600 s (3600), each with its own message. Each wait prints
   `roundtrip-wait step= total_s= longest_quiet_s= events=` and the
   margins `protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited.quiet`
   and `.total`; the authors' evaluate keeps the old clock and name. The
   assertion is the same claim made per class (the five digests of each
   side compared, quotes removed on both). Forced with
   `KAJO_ROUNDTRIP_SLOW_MS=15000`: the start's test with the same total
   delay in its one evaluate (a seam patch never committed,
   `step0/0b/patches/before-seam.diff`) failed 3 of 3 at its 60 s clock;
   the new wait passed 3 of 3 (76 s a step, longest quiet 15.7 s). Plain
   debug, idle: the two waits 1.0 and 0.3 s (the start's one evaluate 0.93
   s). What the 290 s of part 3b's gate were made of is not shown here:
   the evaluates do little work (digests of 4.4 to 9.7 KB a class), so the
   loaded sanitizer gate's line will say whether the time is quiet
   stretches (the target not running the evaluate's Process) or steady
   lines.
### Step 1: what the product's own build pays (measured under a rule)

The rule: `~/kajo-scratch/loop-pin-hot-default/rule/step1-rule.txt`,
written 2026-12-11 18:14:31 (`rule/step1-rule-time.txt`), before the
first row (18:33:12). Eight arms of 20e6b05, each `git archive`d and
built in the product's form (`swift build -c release --product kajo`,
`scripts/build-plain.sh`); the twelve kernels at 1 worker, five runs
with the arms' order rotated, 480 launches, checksums equal on every
launch (`step1/run1.txt`, read by `scripts/read-step1.py` into
`step1/read1.txt`, every launch printed before the medians). Beside it:
load 7.8 at the start (the builds just ended) and 2.3 at the end;
`lghub_updater` 10 to 19 percent of a core, `lghub_agent` 8, `syspolicyd`
and `trustd` 4 to 7.

| arm | how | `interpret` | mod 64 |
|---|---|--:|--:|
| P | the start | 0x10003100c | 12 |
| P2 | built again, a fresh export (not byte-identical: the paths) | 0x10003100c | 12 |
| P0 | P + a dead function in Headless.swift (K=2) | 0x100031040 | 0 |
| P16 | (K=2, 4 words) | 0x100031050 | 16 |
| P32 | (K=3, 2 words) | 0x100031060 | 32 |
| P48 | (K=4) | 0x100031070 | 48 |
| A0 | P with the A/B's two -Xllvm flags, no -enable-testing | 0x1000378c0 | 0 |
| A32 | A0 + a dead function (K=1) | 0x1000378e0 | 32 |

Disassembly (part 3b's script on the plain build's 133 hot-path
functions, `step1/disasm/`): P2, P0, P16, P32, P48 against P and A32
against A0: 133 of 133 the same; A0 against P with nops and labels
removed: 132 of 133, `contextPrimitive` differs (the flags change its
code; A0 is read as the flags' form, not as placement).

Median cycles over P, 1 worker (fastest launch over P's fastest in
brackets; instructions within 0.03 percent of P's on every row and arm,
so every difference is placement):

| kernel | P2 | P0 | P16 | P32 | P48 | A0 | A32 |
|---|--:|--:|--:|--:|--:|--:|--:|
| alloc | 1.001 | 0.988 | 0.976 | 0.980 | 0.980 | 0.988 | 0.982 |
| arith | 1.000 | 1.013 | 1.013 | 1.015 | 1.013 | 0.999 | 1.000 |
| closures | 0.998 | 0.983 | 0.983 | 0.983 | 0.977 | 0.991 | 0.994 |
| fib | 0.997 | 1.000 | 0.978 | 0.996 | 0.987 | 0.990 | 0.993 |
| floats | 0.999 | 1.009 | 1.012 | 1.011 | 1.012 | 1.002 | 1.000 |
| ivars | 0.998 | 1.006 | 1.006 | 1.006 | 1.006 | 1.003 | 1.003 |
| sends | 1.000 | 1.000 [0.989] | 0.989 | 0.986 | 0.981 | 0.987 | 0.986 |
| storeheavy | 1.000 | 1.010 | 1.008 | 1.009 | 1.009 | 1.006 | 1.004 |
| walk | 0.994 | 0.993 | 0.995 | 0.999 | 0.995 | 0.992 | 0.986 |
| st-closures | 1.000 | 0.999 | 0.998 | 0.999 | 0.986 | 0.997 | 1.003 |
| st-ivars | 1.000 | 1.007 | 1.007 | 1.009 | 1.008 | 1.006 | 1.003 |
| st-sends | 0.999 | 0.997 | 0.995 | 0.997 | 0.991 | 0.993 | 0.996 |

By the rule (`step1/read1.txt`, its last lines):

- E, the spread (P2 against P) = 0.0060.
- Clause 1: R over the five plain places is 0.0190 (`sends`), 0.0094
  (`st-sends`), 0.0146 (`st-closures`), 0.0097 (`storeheavy`), 0.0152
  (`arith`), 0.0065 (`ivars`): three rows past max(2E, 0.01), so the
  plain build is **SENSITIVE**.
- Clause 2: the geometric means over the six rows (P 1.0000, P0 1.0041,
  P16 1.0013, P32 1.0020, P48 0.9975); no place is within E of P48 on all
  six, so the place is **48 mod 64**.
- Clause 3: A0 against P48 is faster past E on 1 of the six rows and
  slower past E on 3 of the twelve (`alloc` 1.009, `closures` 1.014,
  `st-closures` 1.011): **the product does not take the A/B's flags**.
- Clause 4, read: A32 against A0 within 0.6 percent on every row (the
  product with the flags but no `-enable-testing` is not sensitive to the
  loop's place as the A/B's builds are); `floats` 1.009 to 1.012 in every
  padded plain arm; decision 90's rows `arith`, `ivars`, `st-ivars` read
  1.006 to 1.015 in every padded arm and 1.000 in P: the start's layout
  is the lucky one there.

What this says the product's build pays: nothing that the start's own
layout pays more than the other four places on average (P's geometric
mean is the second best); its rows move by up to 1.9 percent with the
layout after `Headless.o`, and which rows win follows the layout, not the
loop's line offset alone (P0 and P48 differ by 1.9 percent on `sends`
and by nothing on `arith`). Not read: the Mac shell's, a generated app's
and `dist.sh`'s binaries (below, from the gates by hand). No device was
measured in this module.

### Step 2: the pin and its gate

The addendum to the rule, written after step 1's table and before
step 2's first row: `rule/step2-addendum.txt` (18:52:42; the first row
19:00:07).

Probes (`probes/section/`, swiftc 6.4.2):

- `@_section` is renamed `@section` and needs no experimental feature; a
  function in `__TEXT,__kajo_loop,regular,pure_instructions` compiles on
  the Mac (`a.swift`, `b.swift`), for `arm64-apple-ios18.0` (the section
  in the object) and in Swift 6 mode with strict memory safety, under a
  conditional attribute `#if canImport(Darwin)`; `-sectalign __TEXT
  __kajo_loop 0x40` at the link puts it on a 64-byte line (0x...7c0;
  without the flag 0x...7a8). objdump disassembles it by its symbol (nm
  type `S`, not `T`: every script that looks functions up by `T`/`t`
  must read `S` too for a sectioned function).
- 48 mod 64 (the rule's place) by layout alone: a 64-byte-aligned
  constant cannot be given to `@section` (a struct initializer "is not
  supported in a literal expression"), and a kept (`@_used`) lead
  function of 48 bytes in the same section is placed after the loop, not
  before (`e.swift`). Only an order file in every link would hold 48; it
  was not built.
- Not probed, since no candidate passed: `unsafeFlags` in a package that
  Xcode builds as a local dependency (the shells), the frameworks' spec,
  a generated app's link, Linux (`#if canImport(Darwin)` leaves the
  attribute out there).

Candidates, each in the product's form (against P) and the A/B's form
(against ABs, 20e6b05 with the A/B's flags and `-enable-testing`), one
run of step 1's form, 420 launches (`step2/run1.txt`, `step2/read1.txt`):

| arm | patch | `interpret` | mod 64 | kajo bytes | `__text` |
|---|---|--:|--:|--:|--:|
| P | - | 0x10003100c | 12 | 4 107 656 | 1 960 068 |
| C1p | `patches/C1.diff`: `-Xllvm -align-all-functions=6` on `KajoVM` | 0x100037b80 | 0 | 4 308 152 | 2 157 988 |
| C2p | `patches/C2.diff`: `interpret` in `__kajo_loop`, `-sectalign` on kajo's link | 0x1001de780 | 0 | 4 108 120 | 1 954 568 (+5612 in `__kajo_loop`) |
| ABs | - | 0x10003ad80 | 0 | 7 702 472 | 2 682 344 |
| C1a | C1 | 0x100057140 | 0 | 8 515 848 | 3 481 640 |
| C2a | C2 | 0x10028e640 | 0 | 7 702 440 | 2 675 080 |

Disassembly (`step2/disasm/`): C2 against its base, with local labels
and nops removed, 133 of 133 (product) and 411 of 411 (A/B form) the
same; without that removal `interpret` differs only in its local labels'
numbers (the base has one more label, at its first instruction). C1
against its base with nops removed: 133 of 133 and 411 of 411.

Median cycles over the form's base (instructions within 0.05 percent):

| kernel | P2/P | C1p/P | C2p/P | C1a/ABs | C2a/ABs |
|---|--:|--:|--:|--:|--:|
| alloc | 0.994 | 0.973 | 0.971 | 1.010 | 1.000 |
| arith | 0.997 | **1.012** | **1.026** | 0.999 | 0.999 |
| closures | 1.001 | 0.984 | 0.978 | 0.986 | 0.997 |
| fib | 0.999 | 0.989 | 0.990 | **1.014** | 0.996 |
| floats | 1.000 | **1.011** | **1.012** | **1.018** | 0.948 |
| ivars | 1.001 | 1.007 | **1.009** | 1.001 | 1.002 |
| sends | 0.999 | 0.995 | 0.985 | 0.999 | 1.001 |
| storeheavy | 1.000 | 1.007 | 1.007 | 1.001 | 0.998 |
| walk | 0.993 | 0.996 | 0.991 | 1.000 | 0.995 |
| st-closures | 0.998 | 0.994 | 0.990 | 0.991 | 0.996 |
| st-ivars | 1.001 | 1.009 | 1.006 | 1.000 | 0.998 |
| st-sends | 0.997 | 0.992 | 0.990 | 1.003 | 1.002 |

Every launch of C2p's `arith` (6261 to 6370 million cycles) is slower
than every launch of P's (6124 to 6191). By the bar (`E` = 0.006, past
1.5E fails; between E and 1.5E run again): C1p fails (`arith`, `floats`),
C2p fails (`arith`, `floats`, `ivars`), C1a fails (`alloc`, `fib`,
`floats`), C2a passes (no row past E; `floats` 5.2 percent faster). No
candidate passes in both forms, so **nothing is pinned**; the near rows
were not run again (each candidate already failed on a row past 1.5E).
Beside the run: load 2.1 at the start and 2.4 at the end;
`lghub_updater` 28 then 10 percent of a core, `mediaanalysisd` 19,
`trustd` 16 then 7.

The gate, built as printed lines that fail nothing:

- `just arc-check` (`scripts/check-hot-path-arc.sh`, its check 5) builds
  the product's form as well (`swift build -c release --product kajo`)
  and prints `loop: <binary> interpret=0x... mod64=<n>` for its own
  `-enable-testing` build's linked `kajo` and for `.build/release/kajo`.
  `KAJO_ARC_LOOP_MOD=<n>`, by hand, makes any other offset fail the gate
  (exit 3), the check a pin would turn on. On this module's working tree
  with step 3's code (`gates/arc-check-1.txt`, 71 s): `interpret` at
  0x100036ef8 (56 mod 64) and 0x100032c08 (8 mod 64), where the start's
  were 44 and 12: step 3 adds code to `kajo`'s own module, which links
  before `KajoVM`, and the loop moved by 7164 bytes in the product's
  build (8844 in the `-enable-testing` one) with no change to the VM. With `KAJO_ARC_LOOP_MOD=0` (`gates/arc-check-broken-mod0.txt`): two
  `FAIL: interpret starts at <n> mod 64 in <binary>, not 0` lines, `FAIL:
  the loop's place`, exit 3.
- `scripts/ab.sh` writes `# loop base|head interpret=0x... mod64=<n>`
  into its `bench.txt` and prints it; `scripts/ab-table.py` prints the
  two places above the table and marks **THE LOOP'S PLACES DIFFER** when
  they do.
- `just new-check` ends each product's row with `interpret=0x...
  mod64=<n>` (or `interpret=none` when the symbol is not kept), and the
  `macos-release` row with the checkout's `kajo`'s.
