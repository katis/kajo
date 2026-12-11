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
  have nothing that holds the loop either. The A/B now prints both
  sides' places and marks the table when they differ; in the tier's
  A/B the head's loop sits at 32 mod 64 and the base's at 0, and the
  rows decision 105 found 3 percent slower there read 1.000 (the cost
  follows the whole layout, not the line offset alone).
- The one candidate that holds the A/B's form (C2, the loop in a section
  of its own) is not built, because it costs the product's form; pinning
  the A/B's builds alone (a flag only `scripts/ab.sh` passes) is a
  question for the owner, not built.
- `kajo test`'s default is the hot JIT on macOS only for the CLI; the
  development target (`kajo run --protocol`) keeps its refusal and the
  Mac apps link no lowering (not in this module, as briefed).
- The step 3 measurement ran on e403ecd; the final code commit c72a455
  changes one line of `Sources/KajoDev/Client.swift` (21a5c94, a message
  text) and a test file, nothing `kajo test` runs.
- The debug rows of step 3's measurement run `--no-verify`, as the debug
  gates do; at the debug build's own level (`verify=all`) one launch of
  the kernel's 268 tests took 363 s and the rows were not run so.
- Which request's Process held the class in part 3b's failing tag test is
  not shown: the forced run shows the hold, and no gate of this tier was
  refused (asks 1 everywhere). The reading below names the likely one.
- In the loaded sanitizer gate the round trip's listing still has one
  quiet stretch of 117 s (0.39 of its 300 s bound): one class's line,
  Object's, made by `Smalltalk methodListsOf:`, which concatenates a line
  per method. Not changed (the kernel is not this module's).
- No device was measured in this module (the iPhone ran only the tier's
  own matrix).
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
   s). Under the sanitizer beside twelve loops by hand
   (`runs/tsan-new/test.txt`): the listing 40.3 s with its longest quiet
   stretch 22.3 s, the sources 10.5 s (6.9); in a release build both
   under 0.1 s. So the listing's one long stretch is one class's line:
   `Smalltalk methodListsOf:` builds each class's text by concatenating
   a line per method (`out := out , ...`), quadratic in the methods, and
   Object has the most. That is a reading of what the wait is made of,
   not a measurement of part 3b's 290 s, which the tier's own line will
   read. The kernel's method is not changed here.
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
### Step 3: `--jit hot` as `kajo test`'s default

- `kajo test <image>` with none of `--jit`, `--compile`, `--native` and
  `--bind-late` runs as `--jit hot` on macOS when the image is a
  development image and the lowering is found with this kajo's memory
  front (`jitByDefault` in `Sources/kajo/Compile.swift`, which calls
  `jitBeforeStart` with `byDefault: true`: each failure after the option
  checks is answered as a `JitFallback` and nothing is set). A listing
  (`--list`) takes no default.
- When the default cannot compile, the tests run interpreted and one line
  says why, on the standard error:
  `kajo test: the default engine is the hot JIT, and <why>; the tests run
  interpreted (--jit off names the interpreter)`, and the summary says
  `engine=interpreter fallback=<word>`. The words: `no-lowering` (no
  library: `KAJO_LOWER_LIB` naming no file, or none found),
  `no-memory-front`, `interface` (another memory front's interface),
  `refused` and `full` (the first unit's region), `facts`, `lowering`,
  `nolowering` (the first unit's other causes), `image` (the image cannot
  be read for compiling), `region` (a `KAJO_COMPILE_REGION_MIB` with no
  region). A release image runs interpreted with no line and no
  `fallback=`. On Linux and other systems the default is the interpreter,
  with no line (`#if os(macOS)`; the usage text says so).
- `KAJO_JIT_DEFAULT_SEAM=interface|full`: the two causes no environment of
  a real run makes for the default, read by the default only (tests).
- `--jit off` names the interpreter for `kajo test` and `kajo run`; beside
  `--compile` or `--native` it is refused (exit 2).
- An explicit `--jit hot` keeps its refusals (no lowering: exit 1).
- Every `kajo test` summary's line `kajo test: engine=<e>[ fallback=<w>]
  verify=...` and every `kajo run` line's last field `engine=<e>` name the
  engine: `interpreter`, `jit-hot`, `jit-all`, `jit-product`, `compiled`
  (`--compile`), `module` (`--native`). `kajo run` stays interpreted by
  default.

Tests (`Tests/KajoCompilerTests/TestEngineTests.swift`, eight, each
running the `kajo` beside the test bundle on the kernel and the fixture
project with `--filter BooleanTest`; `KAJO_ENGINE_TEST_KAJO` names another
`kajo`): the default picks `jit-hot` and the summary and the native event
say so; with `KAJO_LOWER_LIB` naming no file the default falls back,
says why and every test passes; the same with `KAJO_COMPILE_REFUSE=1`;
the seam's `interface` and `full`; a release image runs interpreted with
no line; `--jit off` runs no compile thread (no native event) and is
refused beside `--compile`; an explicit `--jit hot` with no library still
exits 1; a `kajo run` line ends `engine=interpreter`. On the start's
`kajo` (`step0/engine-tests-on-start.txt`, P's binary): 7 of 8 fail, the
explicit-exits-1 test passes, as it should. On the head: 8 of 8
(`step0/engine-tests-1.txt`, 9.4 s).

The gates (rule first: `rule/tiers-rule.txt`, 2026-12-11, before any gate
of this module was timed):

- `kernel-test` (`just kernel-test --no-verify --jit off`) and
  `tools-test` (`... --no-verify --jit off`) name the interpreter, which
  is what they ran before.
- `jit-default`, new (`scripts/gates-lib.sh`): `scripts/lower-build.sh`,
  the development image with tools and types, then `swift run kajo test
  --no-verify` on the kernel and on that image with no engine named; the
  check `gl_check_jitdefault` fails unless both summaries read
  `engine=jit-hot` and no fallback line was printed. By hand on e403ecd
  (`gates/jit-default/out.txt`): 226 s, 271 of 271 and 366 of 366 passed
  under the debug `kajo`'s default. It joins the Smalltalk, Swift and core
  tiers' lists (after `tools-test`, `kernel-test` and `kernel-test`) and
  the weekly run's.
- `native-jit` joins the core tier's list (after `native-cc`): 184 s by
  hand (`gates/native-jit.txt`), under the rule's 492 s (5 percent of
  part 3b's 9846 s).
- What each tier gains in seconds: the Smalltalk tier 226 (its last time
  not known here), the Swift tier 226 (3656 to 4173 s before: 5 to 6
  percent), the core tier 410 (9846 s before: 4.2 percent).
- The Linux gate's `kernel-test` piece names no engine on purpose and
  asserts `engine=interpreter` with no fallback (Linux's default);
  `dist.sh`'s bundled `kajo test` says `--jit off` (that path runs in a
  dmg build only; `dist.sh checkout` does not reach it); `native-check.sh`
  names an engine on every `kajo test` already (`--native`, `--compile`,
  `--jit`, `--bind-late`). `check-tier-test.sh` has 247 checks (240
  before): `jit-default` in each tier that runs the kernel's tests and in
  the weekly run, `native-jit` in the core tier, the kernel gates' `--jit
  off`.

Measured after it was built, reported and not a gate
(`scripts/step3-measure.sh`, `step3/rows.txt`): the kernel's 268 tests
that do not sleep and the development image's 366 (kernel, tools, types)
at 1 worker, under `--jit off` and the default, three launches an arm
alternating, the checkout's release and debug `kajo` of e403ecd (the debug
rows `--no-verify` as the debug gates run; one debug launch at the
build's `verify=all` read 363 s and was stopped and is kept as a line).
Every launch passed every test.

| build | row | `--jit off` wall / CPU s | default wall / CPU s | ratio wall / CPU |
|---|---|--:|--:|--:|
| release | kernel 268 | 5.31 5.30 5.30 / 5.19 5.19 5.17 | 4.16 4.06 4.08 / 4.92 4.90 4.91 | 0.770 / 0.946 |
| release | development 366 | 13.39 13.42 13.39 / 7.36 7.41 7.40 | 11.67 11.69 11.67 / 6.69 6.76 6.80 | 0.872 / 0.914 |
| debug | kernel 268 | 121.22 121.46 121.35 / 121.11 121.33 121.22 | 88.33 88.18 88.31 / 89.46 89.29 89.42 | 0.728 / 0.738 |
| debug | development 366 | 172.74 172.89 172.79 / 166.93 167.09 166.94 | 124.39 125.12 124.59 / 120.07 120.77 120.23 | 0.721 / 0.720 |

(Ratios of the medians.) The release rows agree with part 3b's R7 (5273
and 3941 ms of test run there, 5258 and 3948 here). Beside it: load 2.4
to 3.1, `lghub_updater` 10 percent of a core, `trustd` 8.

### Checks by hand

On 21a5c94 (`gates/run2/summary.txt`, 20:25 to 20:58; the code of the
final commit c72a455, which changes one test file): `just arc-check` rc 0
(20 s; `loop:` 0x100036ef8, 56 mod 64, and 0x100032c08, 8 mod 64; names
162 of 162), the same with `KAJO_ARC_LOOP_MOD=63` rc 3 (its two `FAIL:`
lines), `scripts/seeded.sh` rc 0 (58 s), the three native gates rc 0
(179, 96, 138 s), `NATIVE_CONFIGS=memory` golden and kernel-test rc 0
(70, 30 s), `NATIVE_CONFIGS=jit` golden and kernel-test rc 0 (70, 66 s),
`just ios-check` rc 0, `scripts/check-tier-test.sh` rc 0 (247 checks),
`just apps` rc 0 (0 warnings; on e403ecd it had failed on one warning,
`String(format:)` in the new client wait, which Xcode's toolchain reads
as unsafe and swift.org's does not; fixed in 21a5c94), `just new-check`
rc 0 (`lowering=0` in every app binary; it runs `dist.sh checkout`, so
that ran too; the changed `dist.sh` line is in the dmg path, which no
gate and no by-hand run reached), the Linux gate's `build golden
kernel-test stop vm-tests` rc 0 (791 s; `kernel-test ... engine=interpreter`,
`vm-tests` 661 tests, `failed_tests=0`, `findings_skipped=1`).

The loop's place in each product's binary (every one keeps the local
symbol; `gates/run2/new-check.txt`, `gates/shells-loop.txt`): a generated
app's macOS Debug dylib 0x999f8 (56), macOS Release 0x1003aa6c4 (4),
macOS Release with no native code 0x100056bb8 (56), iOS Release
0x10039d660 (32), iOS Release with no native code 0x100049ba4 (36);
`dist.sh checkout`'s `kajo` 0x100032d70 (48); the Mac shell's Release
`Kajo` 0x1000583e4 (36); the iOS shell's Release `KajoShell`
0x1000553e0 (32). Eight builds, seven places.

The new and changed suites under ThreadSanitizer beside twelve loops
(`scripts/tsan-new.sh`, `runs/tsan-new/`): the first run failed five
engine tests (`runs/tsan-new-1/`): its `kajo` lay in a scratch path
outside `.build` and found no lowering, so the default fell back as
designed; c72a455 has the tests name the checkout's library. Then rc 0,
10 tests, 0 reports, 12 of 12 loops alive, 183 s; the margins: the tag
test's `tagProbeRemoved` quiet 2.0 of 60 s (asks 1), the round trip's
quiet 22.3 of 300 s and total 40.3 of 3600 s, each `kajo` run of the
engine tests 5.9 to 12.8 of 1800 s. The same suites in a release build
(`runs/release-new.txt`): rc 0, 10 tests. `TestEngineTests` plainly on
c72a455 (`step0/engine-tests-2.txt`): 8 of 8, 9.1 s.

The start against itself (`ab-control/`, `scripts/ab.sh 20e6b05` from a
`git clone --local` at 20e6b05 with this module's `ab.sh` and
`ab-table.py` copied in, 21:10 to 21:14, load 4.2 at the start after the builds): both sides' `interpret` at
0x10003ad80, 0 mod 64; at 1 worker every row within 0.995 to 1.002 in
time and 0.997 to 1.001 in cycles; at 8 workers 0.941 to 1.072 in time.

The hot path's disassembly, 20e6b05 against c72a455 (`runs/disasm-final/`,
the copied script that reads sectioned functions too): 411 functions
compared, 411 the same, `interpret` among them.

### The tier

`KAJO_CHECK_OUT=~/kajo-scratch/loop-pin-hot-default/check just check
--tier core` on c72a455 (`check/gates.log`): `check-tier core failed=0
9884s`, 24 gates, every one `rc=0 leftover=0`. The tier tool's own
choice for this diff is the Swift tier (no file under a core directory
changed, the pin not being built); the prompt asks for the core tier and
`--tier core` gave it. `env` in `check/env.txt`.

Gate times against part 3b's `check-2/gates.log` (9846 s): `arc-check`
55 s against 7 (it now builds the product's form too: +48 s),
`native-jit` 137 s (new in the tier), `jit-default` 226 s (new),
`kernel-test` 132 (132), `test-release` 92 (147; its scratch path had
been built by the by-hand release run an hour before, which may be the
difference, not read), `seeded` 82 (116), `tsan-load` 3272 (3372), `swift-test-load` 610
(632), `linux` 1248 (1242), `new-check` 309 (308), `ab` 342 (345),
`matrix-mac` 831 (865), `matrix-iphone` 895 (936). The tier with its two
new gates took 38 s more than part 3b's.

Test counts: the compiler shard 232 tests in 43 suites (224 before; the
eight engine tests), the VM shard 651, the random shard 9, the resume
shard 2, the tools phase 39; 0 sanitizer reports in the five `tsan-load`
files.

Margins (`check/margins.md`): one THIN row,
`protocol.method.compile.aLongChainOverTheProtocolIsAReply` 1016 of 1200
s (0.85) under the loaded sanitizer (0.73 in part 3b's tier; not this
module's), and no PAST row. This module's: the round trip's quiet 117 of
300 s (0.39) and total 227 of 3600 s under the loaded sanitizer (the old
clock read 251, 262 and 290 of 300); its two waits there: the listing
226.6 s with its longest quiet stretch 116.6 s, the sources 96.9 s
(56.0). The tag test's `tagProbeRemoved` 2.0 of 60 s quiet, asks 1 in
every gate (no refusal came). `engine.run` 82 of 1800 s at most.

The tier's A/B (`check/ab/table.md`): the base's `interpret` at
0x10003ad80 (0 mod 64), the head's at 0x10003d360 (32 mod 64), so the
table is marked. At 1 worker in cycles: 0.999 to 1.006, instructions
1.000 on every row; against the start's own spread (`ab-control/`,
0.997 to 1.001 in cycles at 1 worker, both sides at 0 mod 64) `alloc`
(1.006), `arith` (1.004) and `fib` (1.003) are past it by at most 0.005,
with the loops' places differing; `sends` 1.000 and `st-sends` 1.000
where decision 105 read 3 percent for a loop at 32 mod 64 in the same
form of build. So in this A/B a loop at 32 mod 64 costs nothing on the
rows where it cost 3 percent in part 3a: as in step 1, the cost follows
the whole layout, not the loop's line offset alone. At 8 workers 0.953 to
1.017 in time (the control 0.941 to 1.072).

The matrices (`shell-report.py --bar` over every raw row): Mac and
iPhone 159 rows each, 0 launches failed, 0 checksums not ok, 0
fallbacks, 0 unjustified; frames missed only in the oracle ring rows
(`young=stw`: 6, 3, 8 of 1200 on the Mac; 3, 3, 3 on the iPhone) and in
the `hog` rows with the budget off (1192 to 1193, by design) and one
`hog` row with the budget on (1 on the Mac). Delays 100 ms late: 0.

## The main session's check

2026-12-12, under a rule written when the build agent was started
(`~/kajo-scratch/loop-pin-hot-default/verify/rule.txt`, 2026-12-11
18:05; ten clauses) and an addendum written after reading the agent's
tables and before any row of the main session's (00:07). The record is
`docs/decisions/106-loop-pin-hot-default.md`.

- **The tier** (`check/gates.log`): 24 gates on c72a455, each `rc=0
  leftover=0`, `failed=0` in 9884 s; the list is the dry run's for a
  core change with `check-tier-test`.
- **The dispatch loop**: no file under `Sources/KajoVM` changed; the
  disassembly diff is newer than the final code commit and reads 411
  of 411 the same.
- **Steps 1 and 2 on the raw launches.** The tables above are the raw
  files' to the digit, the rule's time is before the first row, and
  the verdicts follow from the rule's clauses. Read by the main session
  and not in the text above: the four padded builds and both pins read
  alike against the start on `arith`, `floats`, `ivars`, `storeheavy`,
  `st-ivars`, `alloc` and `closures`, and every one of them has the
  loop at 0 mod 16 where the start has it at 12; the four pads each
  move the code behind `Headless.o` by 4 mod 16 (52, 68, 84 and 100
  bytes). So the "five plain places" are the start and four places of
  one phase. And by the geometric mean over the twelve kernels the
  two pins read 0.997 and 0.996 of the start: a trade between rows.

The main session's own run (`verify/rows/run1.txt`, `rows/read1.txt`;
the addendum of 00:07:10, the first row 00:12:39): five builds in the
product's form, five kernels at 1 worker, five runs with the arms'
order rotated, 125 launches, checksums and sends equal on every launch,
instructions within 0.02 percent of P's; load 4.8 at the start (the
builds had just ended) and 2.4 at the end. P, P16 and P48 are the
agent's arms built again (its patches); P28 is the main session's pad
(`verify/patches/P28.diff`), the start's phase mod 16 at another offset
in the line; H is the head c72a455 as it is. Median cycles over P:

| kernel | P16 (16 mod 64) | P28 (28 mod 64) | P48 (48 mod 64) | H (8 mod 64) |
|---|--:|--:|--:|--:|
| sends | 0.989 | 0.991 | 0.982 | 0.982 |
| st-sends | 0.997 | 0.999 | 0.992 | 0.993 |
| arith | 1.014 | 1.002 | 1.015 | 1.013 |
| alloc | 0.976 | 0.980 | 0.977 | 0.980 |
| floats | 1.011 | 1.001 | 1.011 | 1.012 |

- The agent's rows repeat: P48 over P reads `sends` 0.982 and
  `st-sends` 0.992 where its table has 0.981 and 0.991, and P16 reads
  0.989, 0.997, 1.014, 0.976 and 1.011 where it has 0.989, 0.995,
  1.013, 0.976 and 1.012. By R3 the two runs agree.
- The phase reading (the addendum's M16) is not decided by its rule:
  P28 lies within the spread of P on `arith` and `floats` and past it
  on `alloc`, in P16's direction. Row by row: `arith` and `floats`
  read fast in the three builds whose code lies at 12 mod 16 (P, the
  agent's second build of P, P28) and 0.9 to 2.6 percent slower in the
  seven that lie at 0 or 8 mod 16 (the four pads, the two pins, the
  head); `alloc` reads 1.2 to 2.9 percent faster in every build but
  the start's two, whatever the phase, and `sends` 0.5 to 1.9 percent
  faster in all but one (the loop at 0 mod 64: 1.000 by the median,
  0.989 by its fastest launch).
- Nothing is built from this. It says where a next look would start:
  two rows follow a 16-byte phase of the code behind `Headless.o`, and
  no arm yet tells the loop's own phase from another function's.
- **The default, by running the head's release `kajo`.**

  On the kernel image that `kajo` built (`verify/r5/`, 271 tests; the
  binary is of 21a5c94, and the commit after it changes a test file):
  with no engine named, `engine=jit-hot`, 271 passed, a native event
  with `"jit":"hot"`, 10.1 s where `--jit off` took 11.4 s; `--jit
  off`: `engine=interpreter`, 271 passed, no native event;
  `KAJO_LOWER_LIB` naming no file: 271 passed, `engine=interpreter
  fallback=no-lowering` and one line ("the default engine is the hot
  JIT, and no lowering was found (KAJO_LOWER_LIB names ..., which does
  not exist); the tests run interpreted (--jit off names the
  interpreter)"); `KAJO_COMPILE_REFUSE=1`: 271 passed,
  `fallback=refused` and one line; an explicit `--jit hot` with no
  library: exit 1 with its own line; `--jit off --compile all`: exit
  2; `kajo run` of `sends` and `fib` with no engine named:
  `engine=interpreter`, checksums 1066666666666668 and 24682992, the
  fixture's. A release image runs with `engine=interpreter` and no
  line, and 265 of its 271 tests pass with 6 errored (exit 1); the
  start's `kajo` reads the same 265 and 6 on the same image, so the
  rule's "a release image passes" was the main session's wrong
  expectation and not the module's doing.
- **The scripts**: every `kajo test` in a gate names its engine but the
  three that mean not to (`jit-default`, the Linux piece, a listing);
  `just kernel-test` by hand runs the default; `just golden` does not
  assert `engine=interpreter`.
- **Step 0**: the forced runs' files hold the counts given; the round
  trip's wait added a public method to `ProtocolClient`
  (`Sources/KajoDev/Client.swift`), which is product code a Debug app
  links.
- **The suites, by the main session.**

  `swift test --filter` over `TestEngineTests`, the tag test and the
  round trip in a plain debug build (`verify/r8-suites.txt`): rc 0, 10
  tests in 3 suites passed in 9.3 s; the tag test asked once
  (`asks=1 refusals=0`), the round trip's two waits took 1.0 and 0.3 s
  with a longest quiet stretch of 0.5 s.
- **The margins**: `protocol.method.compile.aLongChainOverTheProtocolIsAReply`
  read 714, 870, 889, 875 and 1016 of 1200 s in the last five tiers'
  loaded sanitizer gates (parts 2b, 2c, 3a, 3b and this one): growing,
  and the next module's step 0.
- **The doc**: every hunk is inside "As built"; the text above it is
  20e6b05's.

Decided by the main session (the owner may reverse each): recorded with
nothing pinned; pinning the A/B's own builds is an idea row, measured
first; no order file; `native-jit` in the core tier and `jit-default`
in three tiers as built; next is serving under the JIT from the command
line, then the Mac apps (the owner on 2026-12-11: "they should"), then
inlining.
