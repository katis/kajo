# Release with Cranelift, part 5: the default flips and the C generator is removed

## Status

Brief, 2026-12-08, by the main session. The owner, 2026-12-08, to
decision 82's questions: "I'm making a decision here, just remove the old
code generator, and we can work on the iPhone speed when the other work
is done"; asked whether size must pass first: "Remove anyway". Parts 1 to
4 and the size part are built (decisions 80 to 84). Since part 4 every
product's native module is the lowering's; the C generator is still
`kajo aot`'s default, the tests' default producer, two of five
configurations of each native gate and the shells' `native=c`.

A build agent builds it and the main session verifies.

Below, "step" is a step of this part and "part" a part of the module
(`docs/modules/cranelift-release.md`).

Built 2026-12-08 ("As built" below) and recorded as decision 85
(`docs/decisions/85-cranelift-release-part-5.md`).

## What it is

After this part Kajo has one producer of native code. `kajo aot` lowers
and writes one object file; it has no `--producer`. The C generator, its
options, its broken variants, its tests, its gate configurations, the
shells' `native=c` and the tests' compile of generated C are gone. Every
test that ran on a C module runs on a lowered one, or goes with a reason
written in a table.

The removal is the owner's decision and nothing in this part holds it
back. What the removal takes away is said first, in the doc and in the
hand-back.

## What is known (check these before building on them)

The facts with file and line: `~/kajo-scratch/cranelift-part-5/facts.md`
(collected at a449b31, before part 4's record; part 4 changed no file it
names but the ones listed here).

- `Sources/KajoAOT/Generator.swift` (1050 lines) holds the C generator
  (`AOTGenerator`, `Emitter`, `FunctionBody`, `MethodPlan`) and things
  both producers use: `AOTOptions` with its parsing and the subset rule
  (`AOTSubset`). `Sources/KajoAOT/Lowering.swift` names none of
  `MethodPlan`, `declineReason`, `hex`, `Emitter` or `FunctionBody`.
- `AOTOptions`' C-only fields: `returnByLookup`, `groupsPerFile`,
  `inlineStores`, `inlineClosures`, `hot`, `sendHelper`, `sharedTails`,
  `coldMinsize`, `brokenNoSendCount`, `brokenNoFlushAtPoll`. Shared:
  `subset`. The lowering's: every `lower*` and `brokenLower*`.
- Who names the C producer today (`grep -rln
  'AOTGenerator\|NativeProducer\|producer' Sources Tests scripts apps`
  gives 26 files): `Sources/kajo/main.swift` (`runAOT`, default `.c`),
  `Sources/fuzz-kasm/` and `Loader/FuzzEntry.swift` (`KAJO_FUZZ_AOT=1`
  runs both), `apps/Shared/build-images.sh` (the `.c.native.dylib`
  half) with `shellNativeModule` in `Sources/KajoShellCore/Runtime.swift`
  (`native=c`), `scripts/native-check.sh` (the configurations `product`
  and `full`, the oracle at lines 110 to 144, the C half of `cc`),
  `scripts/linux-inside.sh`, the tests under `Tests/KajoVMTests/Native/`
  (`NativeTest.producer`, default `.c`; the C compile with
  `-fsanitize=thread` under the sanitizer; `NativeCache`), the native
  random programs (C by default, the lowering in
  `randomProgramsAgreeWithTheirModelUnderTheLowering`), and tests that
  name C-only options (`AOTProductTests`, `NativeEngineTests`,
  `FloatPathTests`, `LoweringTests`, `GenerationalTests`, `ProcessTests`,
  `SmallFloatPathTests`).
- Since part 4 these name `--producer cranelift` and nothing of C: the
  generated `scripts/build-native.sh` (`Templates.buildNative`, the
  fixture), `scripts/dist.sh`, `scripts/new-check.sh`, the lowering's
  half of `build-images.sh`. The one release, `v0.1` (2026-11-09), is
  older than AOT 2 (2026-11-15), so no released template has a native
  phase at all and none names `--producer`.
- A project generated from a working tree between AOT 2 and part 4 has a
  `scripts/build-native.sh` that calls `kajo aot --subset callees
  --cold-minsize --send-helper` and compiles C. It finds `kajo` in the
  checkout its `project.yml` names (`<checkout>/Prebuilt/bin/kajo`), so
  it keeps that checkout's `kajo` until someone points the project at a
  newer checkout. No released project is of this kind.
- The lowering passes what the C producer passes: twelve kernels with the
  oracle in three configurations, the kernel's 271 and the tools' 332
  tests, both test bundles with every native module lowered (760 tests,
  decision 83, the main session's run).
- `W_NFLOATS` (the float counter's offset) is outside the layout hash
  (decision 83, question 4, recommended into the layout constants here).

## The two nets, and what stands in their place

### 1. The oracle

Today `native-golden` compares the lowering's native-send count for each
kernel with the C producer's in the configuration it stands against
(`lowered-subset` against `product`, `lowered` and `lowered-plain`
against `full`), in every run. Staying, with or without it: the
checksum, the interpreter's `sends` equal to the native run's,
`nativeSends != 0`, every generated method bound, and `lowered` at 8
workers against the interpreter.

Starting position: the counts on which both producers agree on this
part's starting commit become a fixture. One text file (a line per
kernel and configuration; beside the kernels or where the agent finds
better) holds the native sends at 1 worker. `native-golden` compares the
lowering's count with the file. A change of the lowering that changes a
count changes the file in the same commit and says why, as the size
ceiling does.

What the fixture does not give: a second implementation that disagrees
when the bytecode set, the subset rule or the facts change. The doc says
so. The interpreter stays the oracle for results.

### 2. The sanitized compile and the warnings

Under ThreadSanitizer the tests compile the generated C with
`-fsanitize=thread` (`Tests/KajoVMTests/Native/NativeSupport.swift`), so
the sanitizer sees the generated code's own loads and stores; and
`native-cc` compiles every generated file `-Wall -Wextra -Werror`. The
sanitizer reported nothing there in any recorded run since AOT 1
(`docs/modules/aot.md`, `aot-product.md`, ADR 0015). Cranelift's code is
invisible to the sanitizer; the VM's slow paths it calls stay
instrumented. Cranelift's verifier is what stands for the warnings.

What the lowering has today: the verifier on every function, the
`stlr`-then-`ldar` check on the object, the store counters, the store
and float steps of the random programs under every stress configuration,
its broken variants. Reached by no test: the conflict half of the inline
store (decision 82).

Starting positions, bounded in step 1 before anything is built:

- **A store table.** The size part gave every instruction the lowering
  builds a source location naming what it is for and read Cranelift's
  byte ranges per location (`~/kajo-scratch/cranelift-size/patches/map.py`,
  never committed). The same map names every store instruction of the
  object by purpose. A check in `native-cc` classifies each store of the
  kernel image's object as frame or stack, as worker-private, or as a
  heap store, and requires every heap store to be the atomic form
  followed by the post-store check. A store with no row fails. Today's
  check asserts what follows each `stlr`; the table asserts that nothing
  else writes the heap.
- **The conflict half**: a test switch or a seeded configuration that
  makes the post-store check fail on purpose, read by
  `nativeStoreConflicts` above 0, with a broken variant.
- Loads of words a relocator may write are relaxed atomic loads, the
  same `ldr` on arm64: nothing in the object tells them apart. Say that
  this rests on the lowering's source being read.

What is lost and not replaced: a sanitizer's view of a race between
generated code and a collector thread. The record says so first.

## The rule, written before the numbers

Copy this section with its time into `~/kajo-scratch/cranelift-part-5/`
before any number of step 1 is read. The brief is committed already.

- **The removal is not held** by any clause here (the owner). A clause
  not met is said first.
- **The fixture clause.** A kernel's count is in the fixture if five
  runs of each producer at 1 worker give one number, the same for both
  producers, on the Mac; and, for the kernels the Linux gate lowers, if
  the container gives that number too. A count that moves is left out
  and said with its values; `native-golden` then keeps for that kernel
  only what stays.
- **The store-table clause.** The table is built if it can be made from
  the kernel image's object in at most 60 s and needs at most 80 lines
  of product code under `lower/` and `Sources/`. If not, the smaller
  form is built: the lowering counts its stores by purpose and prints
  them on its line, and `native-cc` compares the sum with the object's
  store instructions. If the smaller form does not fit the bounds
  either, neither is built and the doc says what stands (today's check).
- **The conflict clause.** The test is built if a switch can force the
  conflict without changing code a product runs (a test switch of the
  VM, or a flag of the lowering that only a test sets). If it cannot,
  say what was tried.
- **Every C-only test has a row** before any is removed: what it
  asserts, and one of: runs on the lowering as it is; has a lowering
  twin (named); is the C generator's own and goes; has no lowering form
  (why). The same for each C broken variant.
- A clause that can be read two ways is read the stricter way; the
  other reading is said with what it would have decided.

## Parts

### Step 1: bounds; nothing is removed

1. The counts: five runs a producer, a kernel and a configuration at 1
   worker; the Linux container's for its ten kernels. Kept as a table.
2. The store table: how many store instructions in the kernel image's
   product object, how many purposes, how long the read takes, how many
   lines the map needs as product code.
3. The conflict half: what forces it.
4. The table of tests and broken variants (the rule's fifth clause), and
   of every script line and gate configuration that names the C
   producer.
5. Gate times today for the gates that will change (`native-golden`,
   `native-kernel-test`, `native-cc`, the test gates' native tests, the
   Linux gate, `fuzz-kasm` under `KAJO_FUZZ_AOT=1`), from
   `~/kajo-scratch/cranelift-part-4/check/gates.log`.

### Step 2: the choice and the fixture

The choice (the fixture's kernels, the store table's form, the conflict
test's switch) written in this doc. The fixture written from step 1's
counts and committed with the gate reading it while the C producer is
still compared, so one run of `native-golden` shows the fixture, the C
producer and the lowering agree.

### Step 3: the default flips

`kajo aot` lowers by default. `NativeTest.producer` is the lowering.
Every gate passes with the C producer still in the tree and reachable
(`--producer c`). This is the commit a bisect can stand on; run the
native gates and both test gates' native suites on it by hand and keep
the outputs.

### Step 4: the removal

- What both producers share moves to a file of its own first
  (`AOTOptions` without the C-only fields, the subset rule), in a commit
  that changes no behaviour.
- Then: the C generator and `AOTOutput`; the C-only options (an
  argument that names one is refused with a line that says the C
  generator is gone and names `KAJO_NATIVE=NO` and a newer checkout's
  script); `--producer` (refused with a line that says there is one
  producer; the template, the fixture, `dist.sh`, `new-check.sh`,
  `build-images.sh` and `linux-inside.sh` stop naming it);
  `NativeProducer`, `KAJO_NATIVE_PRODUCER`, `producerOverride`; the
  tests' clang compile and `NativeCache` if nothing compiles any more
  (the linker driver stays); the C configurations of the native gates
  and the oracle's comparison (the fixture stays); the C half of
  `native-cc`; the shells' `.c.native.dylib` and `native=c`;
  `KAJO_FUZZ_AOT`'s C half; the tests and broken variants the table
  sends away.
- `scripts/check-tier.sh`'s rows and `scripts/check-tier-test.sh`'s
  checks follow what the scripts now do.

### Step 5: what replaces the nets

By the choice: the store table or its smaller form in `native-cc` with
its broken variant (`LOWER_BROKEN_PLAIN_STORE` exists); the conflict
test with its broken variant.

### Step 6: the layout constant and the docs

- `W_NFLOATS` into the layout constants the hash covers. Every module
  made before is then refused at bind with the layout-hash line; say so
  and check `new-check`'s stale row still reads its refusal.
- ADR 0015 gets a "Built" note; `docs/modules/aot.md`, `aot-product.md`
  and `native-by-default.md` get a status line each, not a rewrite;
  `docs/CONTEXT.md` if it names the C generator.

## Tests

Before the code where possible.

- The fixture: a planted wrong count fails `native-golden` with the
  kernel and both numbers; a kernel with no line fails. Run each once
  and quote the line.
- The refusals: `--producer c`, `--producer cranelift` and one C-only
  option each answer their line and a non-zero status; a unit test and
  one quoted run.
- The store table (or the smaller form): the broken variant that emits
  a plain heap store fails the check and the line names the store.
- The conflict half: `nativeStoreConflicts` above 0 in the new test, and
  its broken variant fails a named check.
- Both test bundles on the final code commit: the command and the count
  it prints, against the count before with the removed tests subtracted
  by name.
- `new-check` whole; `just apps` with and without `KAJO_SHELL_AOT=1`;
  the Linux gate's `golden` piece and VM pieces by hand before the tier
  (its native modules are the lowering's now).
- An old script against the new `kajo`: the fixture's
  `build-native.sh` as the commit before part 4 had it (4fac14e), run
  by hand, ends in
  the refusal's line and the script's own line that names
  `KAJO_NATIVE=NO`.
- A changed gate script is run once on its own before the tier.
- One run of the native suites under the sanitizer beside twelve loops.

## The bar

- Step 1's tables, each with its file; the rule's copy with a time
  before the first number.
- The choice committed before step 3's first commit.
- No file under `Sources/`, `Tests/`, `scripts/` or `apps/` names the C
  producer: a grep whose pattern and count (0) are in the doc, and what
  the pattern cannot see said beside it.
- The default `kajo`'s code outside `KajoAOT` and the `kajo` command's
  own file: equal, or each difference explained (`W_NFLOATS` moves the
  hash).
- `just check` on the final code commit: the core tier. Gate times
  against part 4's, with the change of each gate that changed said.
- `kajo`'s size before and after, the package's and the distributed.
- One quoted run of every option, switch and line this part adds, and a
  list of every option, switch and environment variable it removes.
- The hand-back read against this brief's lists item by item.

Speed is not measured: the product's module is the one part 4 shipped.
The devices are not needed; if a device run is made, both devices end
with the repository's own shell.

## Rules of the house that bind here

- `docs/PROCESS.md` in full. Work files in
  `~/kajo-scratch/cranelift-part-5/`; results and builds apart.
- `scripts/lower-build.sh` is the one place cargo is called. No change
  to `lower/Cargo.toml` or `Cargo.lock` but a crate the lock file
  already names becoming a direct dependency at the locked version.
- Signing is the owner's; nothing is released; no entitlement file.
- A list the compiler cannot keep is kept by a table test: if the store
  table or the fixture has rows a person maintains, a test fails on a
  row that is missing.
- When a configuration goes, each switch is checked to still change
  something.
- `AGENTS.md` and `docs/PLAN.md` are the main session's.

## Not in this part

The iPhone's speed on `walk`; the return helper (the owner: "not now");
the send helper everywhere; the native tier's core; x86-64; a release;
whether the distributed `kajo` keeps the lowering linked in (decision
84's question 1: it does until the owner says otherwise).

## Deliverables

Step 1's tables and the choice; the fixture and the gate reading it; the
flip as one commit; the shared code moved in a commit of its own; the
removal; what replaces the nets, with broken variants; `W_NFLOATS` in the
layout constants; the docs' status lines; this doc's "As built"; a
hand-back map (commits, each number with its file, `gates.log`,
deviations, not done, what was lost and not replaced, found and not this
part's, open questions with recommendations, processes checked dead).

## Open questions

Decisions only; build the recommended option where one is given.

1. Is a fixture of the counts both producers agreed on enough in place
   of the oracle? Recommended: yes, with what it does not give said.
2. The store table, its smaller form, or today's check alone?
   Recommended: by the rule's clause.
3. What does a project generated between AOT 2 and part 4 (none was
   released) meet when it is pointed at a new checkout? Recommended: a
   refusal of the old options
   that names the fix (the script a new `kajo new` writes, or
   `KAJO_NATIVE=NO`). Reading the old options and writing an object
   where the script expects C would fail later and say less.
4. Does `--producer` go entirely? Recommended: yes, if no release
   shipped a script that names it; one producer needs no flag.
5. Do the gates keep their names (`native-cc` compiles no C any more)
   and the configurations theirs (`lowered-subset`, `lowered`,
   `lowered-plain`)? Recommended: yes. The records name them and no
   tier's gate list changes; the script's header says what each is now.
6. Does the tests' disk cache of native modules stay? Recommended:
   removed if nothing compiles; kept with a new key only if step 1 shows
   the lowered modules' link time is worth it in the gates.

## As built

Built 2026-12-08 by a build agent from the starting commit 2f8d8dc (tree
clean). The rule above was copied to
`~/kajo-scratch/cranelift-part-5/rule.txt` at 17:01:12 (`rule-time.txt`),
before step 1's first number. Work files are in
`~/kajo-scratch/cranelift-part-5/`; step 1's tables are
`step1/tables.md`, each with its raw file beside it. Toolchain: swift.org
6.4.2 (swiftly) first on PATH, cargo 1.100.1.

### Step 1: the bounds

1. **The counts** (`step1/counts-mac.txt`, `step1/linux-1/golden.txt`,
   `step1/linux-2/golden.txt`). Five runs of each of the five
   configurations at 1 worker on the Mac: every one of the 60 rows gave
   one number in all five runs, and each lowering configuration equals the
   C configuration it stands against on all twelve kernels
   (`lowered-subset` = `product`, `lowered` = `lowered-plain` = `full`).
   Two runs of the Linux gate's `golden` piece gave the `lowered` count for
   its ten kernels. The starting position held: nothing is left out.
2. **The store table** (`step1/store-table.txt`; the probe
   `scripts/store-table-patch.py` and `scripts/store-check.awk` there).
   The kernel image's product object: 62 848 store instructions, 369 with
   sp as base (prologues, spills), 45 654 to the Process's frame, 15 933 to
   the worker's own state, 892 to the heap (892 `stlr` in the object), 0
   without a row: three purposes and the machine stack. Made and read in
   6.8 s (2.0 s lowering with the table on, 4.8 s `otool` and the check;
   three runs). 31 lines added to `lower/src/lib.rs`, none in Swift. The
   probe's first form left 6 stores in two functions without a row: a
   source location is stored relative to the function's first one, and
   1 - 2 is Cranelift's "no location"; the purposes are 1000 apart since.
3. **The conflict half** (`step1/conflict-probe.diff`). Relocation stress
   did not force it: 64 objects bumped 19.2 million times beside a
   churning Process under every-block relocation at every cycle, every
   copy perturbed (probability 1, up to 200 µs): `nativeStoreConflicts=0`
   and `storesRedone=0`, interpreted as well. The relocation tests' step
   functions do: `kept(0)` held RELOCATING after its copy, `setPair:` run
   natively on worker 1, the switch 20 ms later: x=7 y=8
   `nativeStoreConflicts=1 storesRedone=1`.
4. **The tests and broken variants** (`step1/tables.md`, section 4), and
   the script lines (`step1/script-lines.txt`: 36 lines in 8 files).
   `brokenNoSendCount` and `brokenNoFlushAtPoll` are not the C generator's
   alone: the lowering implements both (flags 2 and 4); they stay.
5. **Gate times** (`step1/tables.md`, section 6): from
   `~/kajo-scratch/cranelift-part-4/check/gates.log`. The native random
   programs under the C producer took 590.6 and 676.5 s in part 4's two
   test gates with every module a disk-cache hit, under the lowering 461.8
   and 555.5 s with no disk cache (`step1/random-native-times.txt`).

Facts that were wrong: `facts.md` named `brokenNoSendCount` and
`brokenNoFlushAtPoll` C-only; the size profile's script is
`~/kajo-scratch/cranelift-size/step1/patches/map.py`; there is no
`GenerationalTests.swift`, and `ProcessTests` names "producer" only as a
Smalltalk method.

### Step 2: the choice

- **The fixture's kernels: all twelve, in all three lowering
  configurations** (and, while the C producer is here, its two). The
  fixture is `scripts/native-sends.txt`, a line per configuration and
  kernel, not beside the kernels: a file under `scripts/` has a row in
  `scripts/check-tier.sh`, and its row says it owes `native-golden`, so a
  change of the fixture alone runs the gate that reads it (a file under
  `Tests/` would owe the Swift tier, which has no native gate).
  `native-golden` fails a kernel whose count differs (the line names the
  kernel, the count and the fixture's) or that has no line;
  `KAJO_NATIVE_SENDS` names another fixture for a run by hand. The Linux
  gate's `golden` piece compares its ten `lowered` counts with the same
  file.
- **The store table, the full form** (the clause: 6.8 s of 60, 31 lines of
  80). The lowering gives each store a source location naming its
  purpose and writes, when asked, a row per store range of each function;
  `native-cc` classifies every store instruction of the kernel image's
  object (for the Mac and for iOS) and fails on a store with no row and on
  a heap store that is not a `stlr`. A flag of the lowering asks for the
  table (`kajo aot --store-table` writes `kajo_native.o.stores`), so no
  environment variable decides what the library writes.
- **The conflict test's switch: none in the product.** The relocation
  tests' step functions (`stepBegin`, `stepCopy`, `stepSwitch`, test
  surface of the VM) hold the object RELOCATING; the broken variant is a
  flag of the lowering that only a test sets (the conflict's slow path
  left out).
- **Question 6: the tests' disk cache goes** with the C compile: the
  lowered random programs, with no disk cache, took less time than the C
  ones with every module cached (step 1, 5).

The fixture's commit: one run of `native-golden` in all five
configurations (`step2/native-golden.txt`, rc 0) shows the fixture, the C
producer and the lowering agree on all twelve kernels, the oracle's
comparison still in it; with a fixture whose `lowered-subset fib` was
79875842 and which lacked `lowered-subset walk`
(`step2/native-golden-planted.txt`, rc 1): `fib FAIL the fixture: native
sends 79875841, the fixture's lowered-subset fib has 79875842` and `walk
FAIL the fixture: no line for lowered-subset walk in .../planted-sends.txt`.
The Linux gate's `build golden` (`step2/linux-golden.txt`, rc 0): its ten
lowered kernels "native sends ... as the fixture". `check-tier-test`: 228
checks, ok (`step2/check-tier-test.txt`).

### Step 3: the flip (0124a98)

`kajo aot` lowers by default (`--producer c` still wrote the C files) and
`NativeTest.producer` is the lowering (`KAJO_NATIVE_PRODUCER=c` the C
generator); `scripts/native-check.sh`'s `product` and `full` and the
shells' `native=c` named `--producer c`. Run by hand on that commit
(`step3/`): `native-golden` rc 0 in 395 s (all five configurations, the
fixture and the oracle), `native-kernel-test` rc 0 in 191 s, `native-cc`
rc 0 in 132 s (the C files 0 warnings for the Mac and iOS, the lowering's
section, `stlr` pairs and size ceiling); the native suites, 47 tests, plain
(`native-plain.txt`, 331.9 s) and under the sanitizer (`native-tsan.txt`,
0 reports): all passed. The native random programs ran under the
lowering in both `randomProgramsAgreeWithTheirModelNatively` and
`...UnderTheLowering` there.

### Step 4: the shared code moved (c9bb461), then the removal

The move: `AOTOptions`, its parsing and the subset rule went from
`Generator.swift` to `Sources/KajoAOT/Options.swift` unchanged, the C-only
fields with them (they leave in the removal; removing them in the move
would have changed what `kajo aot` accepts). The release `kajo`'s text
moved from 1 892 464 to 1 892 372 bytes: 32 functions differ, 18 of them
in `KajoAOT` and 14 merged stdlib specializations (`Tm`) that KajoAOT's
code uses (`step4/4a-symbols.txt`); `theOptionsParseAndRefuse`,
`everyLeverAnswersWhatTheInterpreterAnswers` and
`theLoweringRefusesTheOptionsItDoesNotImplement` passed on it.

The removal (what goes, what comes in its place):

- `Sources/KajoAOT/Generator.swift` (`AOTGenerator`, `AOTOutput`,
  `MethodPlan`, `Emitter`, `FunctionBody`, `HotForm`); in
  `Sources/KajoAOT/Lowering.swift` `NativeProducer`,
  `unimplementedOptions`, `loweringOnlyOptions` and `refusal`; in
  `AOTOptions` the fields `returnByLookup`, `groupsPerFile`,
  `inlineStores`, `inlineClosures`, `hot`, `sendHelper`, `sharedTails`,
  `coldMinsize` and `arguments`. `brokenNoSendCount` and
  `brokenNoFlushAtPoll` stay (the lowering's flags 2 and 4).
- `kajo aot` has no `--producer`. `AOTOptions.parse` refuses `--producer`
  (any value) and the ten options only the C generator had
  (`AOTOptions.removedOptions`) with one line each that names a newer
  checkout's `kajo new` and `KAJO_NATIVE=NO`, exit 2
  (`step4/refusals.txt`). Its line no longer has `producer=`.
- `KAJO_FUZZ_AOT=1` runs the lowering alone and stops at once with the
  lowering's "not found" line when its library is not built (it would
  otherwise run nothing).
- The shells: `<image>.c.native.dylib` and `native=c` go; any value of
  `native=` but `1` and `0` prints `native=refused native=<v>: native=1
  binds <image>.native.dylib`.
- The tests: `NativeTest.source`, `producer`, `producerOverride`,
  `compile`, `compileFile`, `KAJO_NATIVE_PRODUCER`; `NativeCache.swift`,
  `NativeCacheTests.swift`, `KAJO_NATIVE_CACHE` and
  `.build/native-test-cache` (question 6), with the Linux finding row
  `NativeCacheTests.twoThreadsCompilingOneSourceBothGetAModule`; the
  tests step 1's table sends away (section 4 there). `moduleGenerated`
  is gone; `moduleLowered(from:editingFacts:)` lowers facts edited before
  the lowering (the version and layout-hash refusal test).
  `theLoweringsModuleAgreesWithTheInterpreter` holds the three programs'
  native sends as the numbers both producers agreed on (2, 0 and 1).
  Renamed: `theSlowPathsNoTestForcedAgreeNatively`,
  `theStackGrowsUnderNativeFramesThroughSendsAndBlocks`,
  `theRemovedOptionsAndTheProducerAreRefused`.
- The gates: `scripts/native-check.sh` runs `lowered-subset`, `lowered`
  and `lowered-plain` (the gates and the configurations keep their names,
  question 5), with no oracle and no C half of `cc`; the fixture lost its
  `product` and `full` rows (36 lines). `scripts/linux-inside.sh`,
  `scripts/dist.sh`, `scripts/new-check.sh`, the template and its fixture,
  `apps/Shared/build-images.sh` no longer name `--producer`;
  `scripts/check-tier-test.sh` reads `kajo aot --full` in the Linux
  script and classifies `Sources/KajoAOT/Options.swift`. The template's
  comment on a library beside `kajo` was corrected (`KAJO_LOWER_LIB` is
  used first, one beside `kajo` only by a `kajo` without the lowering).

An old script against the new `kajo` (`step4/old-script.txt`): the
fixture's `scripts/build-native.sh` as 4fac14e had it, in a Sample made by
`kajo new` over a stand-in checkout of this tree, run by hand for
`macosx arm64 macos15.0`: `kajo aot: --cold-minsize was an option of the C
generator, which is gone (...); ... set KAJO_NATIVE=NO ...`, then the
script's own `error: the native module was not built: kajo aot failed.
Set KAJO_NATIVE=NO ...`, rc 1.

After the removal: the native suites, 38 tests (47 less the nine removed:
the two C broken-variant tests, `theGeneratorHasNoGap`,
`theGeneratedCodeNamesTheBarrierWordAndAssertsTheMirrors`, the four cache
tests, `randomProgramsAgreeWithTheirModelUnderTheLowering`), passed in
197.9 s (`step4/native-plain.txt`); the project, distribution and Linux
rows tests passed (`step4/project-tests.txt`); `check-tier-test` 228
checks, ok.

### Step 5: what replaces the nets

- **The store table** (`lower/src/lib.rs`: `LOWER_STORE_TABLE`, 32768;
  `STORE_FRAME`, `STORE_WORKER`, `STORE_HEAP`; `record_stores`; `kajo aot
  --store-table`, `AOTOptions.lowerStoreTable`). Every store the lowering
  builds carries a source location naming its purpose; with the flag the
  object gets `kajo_native.o.stores`, a row per store range of each
  compiled function. `scripts/store-check.awk` (its row in
  `scripts/check-tier.sh` owes `native-cc`) reads it beside `otool -tV`
  of the object: a store with sp as its base is the machine stack, every
  other store needs a row, every heap store must be a `stlr`, and
  `native-cc` adds that the heap stores are as many as the `stlr`s it
  pairs with an `ldar`. The source locations change no code: the kernel
  image's object with the table on is the object without it, byte for
  byte (`cmp`). `native-cc` on this step (`step5/native-cc.txt`, rc 0, 183
  s): `lowered-subset` for the Mac and iOS `stores=62848 stack=369
  frame=45654 worker=15933 heap=892 norow=0 plainheap=0`; `lowered`
  188 829 stores, 1925 heap; `lowered-plain` 182 774, 1901 heap; none
  without a row. Its broken variant, `LOWER_BROKEN_PLAIN_STORE`, in
  `theStoreTableNamesEveryStoreAndAPlainHeapStoreFails` (LoweringTests; a
  row of `linuxRows`: the container has no `otool`): `FAIL heap store not
  a stlr: kn_R19_0+84: 0000000000005290 str x6, [x1, #0x10]` and
  `plainheap=8`. What the table cannot see: a load of a word a relocator
  may write is a relaxed atomic load, the same `ldr` as a plain one; that
  rests on the lowering's source being read.
- **The conflict half** (`aLoweredStoreIntoARelocatingObjectTakesTheConflictsSlowPath`,
  LoweringTests): the relocation tests' step functions hold `kept(0)`
  RELOCATING after its copy, `setPair:` runs natively on worker 1 and
  spins until the switch 20 ms later: `x=7 y=8 nativeStoreConflicts=1
  storesRedone=1`. Its broken variant, `LOWER_BROKEN_NO_CONFLICT` (65536,
  `AOTOptions.brokenLowerNoConflict`, tests only: the post-store check
  left out): `x=20 y=@1 nativeStoreConflicts=0` (both stores went to the
  old body), failing "the store into the old body went unnoticed".

The store table's product code: 81 lines added under `lower/` and
`Sources/` in this step, comments included, of which 12 are the conflict's
broken variant: 69 for the table, against the clause's 80 (the probe of
step 1 was 31 lines with no Swift and no flag). `native-golden` (180 s) and
`native-kernel-test` (97 s) rc 0 on this step, `check-tier-test` 230
checks, ok (`step5/`).

### Step 6: the layout constant and the docs

`W_NFLOATS` (the worker's `nativeFloatAnswers`) is one of
`NativeLayout.constants`, so the layout hash covers it; the facts carry it
from the constants and no longer on a line of their own.
`theLayoutHashCoversTheFloatCounter` (NativeLayoutTests) checks the
constant is the field's offset, once, and that moving it moves the hash.
A module lowered by the flip commit's `kajo` and bound by this one
(`step6/stale-module.txt`): `nativeRefused=its_layout_hash_is_not_this_VM's_build
nativeBound=0`, the kernel's checksum interpreted; the same kernel lowered
here binds 35 methods and answers 120 000 000 floats inline. Every module
made before this commit is refused the same way; `new-check`'s stale row
is read in the gates below. ADR 0015 has a "Built" note; `aot.md`,
`aot-product.md` and `native-by-default.md` a status line each;
`docs/CONTEXT.md` names no C generator.

### What the removal took away and does not replace (said first in the record)

- **A sanitizer's view of generated code.** Under ThreadSanitizer the
  tests compiled the generated C with `-fsanitize=thread`, so a race
  between generated code and a collector thread was visible to the
  sanitizer (it reported none in any recorded run). Cranelift's code is
  not instrumented; the VM's slow paths it calls still are. Nothing
  replaces this view.
- **A second implementation.** The oracle compared the lowering's native
  sends with an independent producer's on every run. The fixture holds
  the counts both agreed on at 2f8d8dc; it does not disagree when the
  bytecode set, the subset rule or the facts change, it only tells that
  a count moved. The interpreter stays the oracle for results.
- **The C compiler's warnings** over generated code (`-Wall -Wextra
  -Werror`). Cranelift's verifier on every function stands there (decision
  81: 39 percent of the lowering's time).
- **The C generator's levers** (`--hot`, `--send-helper`, `--shared-tails`,
  `--cold-minsize`, `--return-marker`, `--no-inline-stores`,
  `--no-inline-closures`) and the by-hand broken variant that edited the
  generated C's activation (fp kept across a stack growth).
- **The tests' disk cache of native modules** (question 6).

### The bar, item by item

- Step 1's tables (`step1/tables.md`, the raw files beside it); the rule's
  copy at 17:01:12, before the first number: met.
- The choice committed before step 3's first commit (5db801b, before
  0124a98): met.
- No file under `Sources/`, `Tests/`, `scripts/` or `apps/` names the C
  producer: the pattern `C generator|C producer|AOTGenerator|NativeProducer|--producer|KAJO_NATIVE_PRODUCER|producerOverride|native=c|\.c\.native|generated C|kajo_native_\*\.c|NativeCache|KAJO_NATIVE_CACHE|native-test-cache|Generator\.swift`
  (`git grep -nE`, `step7/step7-grep.txt`) finds 9 lines, every one the refusal
  this part adds and what checks it: `AOTOptions.removedRefusal` (4 lines,
  its doc comment, the `--producer` case and the two messages), the help
  line of `kajo aot` that names `--producer` as refused, and four lines of
  the tests of the refusal and of the template (`!script.contains("--producer")`).
  Read the strict way, the count is 9, not 0: the brief asks both for no
  file naming the producer and for a refusal whose line says the C
  generator is gone, and the second needs the first's words. The other
  reading (only paths that use the producer count) gives 0. `lower/`, the
  `justfile` and `Package.swift`: 0. No clang compile, no
  `-fsanitize=thread` and no `xargs -P` remain under the four
  directories. What the pattern cannot see: a comment that describes the
  history in other words ("AOT 1's generator", "the other producer,
  removed in part 5"), and the docs, which keep the history on purpose.
- The default `kajo`'s code outside `KajoAOT` and `Sources/kajo/`
  (`step7/step7-code-compare.txt`, `step7/step7-code-compare-2.txt`): the release
  `kajo` of 2f8d8dc and of 52760e5, each built from a `git archive` into
  scratch paths of equal length, disassembled with `otool -tV` and compared
  function by function with addresses, page numbers, call targets and a
  page offset of 0 masked: 15 functions outside the two differ (the main
  session's count from the file; 14 as first written).
  `NativeLayout.constants`' initializer (`W_NFLOATS`, the hash moves),
  and 14 that the removal of `KajoAOT`'s code reshaped: twelve stdlib
  generic specializations and one outlined copy of `NativeMethodInfo` that
  were merged with the generator's copies (`Tm` thunks in one binary,
  whole functions in the other), and the `[Character]` witness accessor.
  Without the masking, every function whose literals moved within a page
  differs (`ldr x4, [x4, #X]` against `ldr x4, [x4]`).
- `kajo`'s size: the package's release build 3 890 312 bytes at 2f8d8dc
  and 3 762 216 at 52760e5 (the scratch trees, text 1 892 460 and
  1 816 496); the distributed `kajo` (`scripts/dist.sh checkout`, the
  lowering linked in) 7 578 504 at 52760e5 (`step7/step7-dist-checkout.txt`)
  against part 4's 7 697 616 for the dmg's `Contents/Helpers/kajo` and
  7 685 976 for its probe (both at other paths, so not comparable to the
  byte).
- Every option, switch and line this part adds, one quoted run each:
  `kajo aot --store-table` (`step5/native-cc.txt`), the refusals
  (`step4/refusals.txt`), the fixture's two failures and
  `KAJO_NATIVE_SENDS` (`step2/native-golden-planted.txt`),
  `LOWER_BROKEN_NO_CONFLICT` and `LOWER_BROKEN_PLAIN_STORE` with the table
  (the two new tests' lines above), the shells' refusal of another
  `native=` value (not run: the shells were built, `just apps` with and
  without `KAJO_SHELL_AOT=1`, but no shell was launched with `native=c`),
  `KAJO_FUZZ_AOT=1` (`pretier/fuzz-kasm-aot.txt`), and its stop when no
  library is found (`step7/step7-fuzz-nolib.txt`: `Fatal error: KAJO_FUZZ_AOT=1:
  KAJO_LOWER_LIB names /nonexistent/libkajo_lower.dylib, which does not
  exist`, rc 133).
- Removed: `kajo aot --producer` and the ten C options;
  `KAJO_NATIVE_PRODUCER`, `KAJO_NATIVE_CACHE`, `.build/native-test-cache`;
  `NativeTest.source`, `producer`, `producerOverride`, `compile`,
  `compileFile`; `NativeCache`; `AOTGenerator`, `AOTOutput`, `HotForm`,
  `NativeProducer`, `AOTLowering.unimplementedOptions`,
  `loweringOnlyOptions`, `refusal`; `AOTOptions.arguments` and its eight C
  fields; the shells' `native=c` and `<image>.c.native.dylib`;
  `native-check.sh`'s `product` and `full`, the oracle and the C half of
  `cc`; `NATIVE_CONFIGS`' two values; the Linux finding row of the cache
  test; nine tests (step 4).

### The gates by hand before the tier (on 52760e5, `pretier/run.log`)

`native-golden` rc 0 181 s, `native-kernel-test` rc 0 97 s, `native-cc`
rc 0 138 s, `check-tier-test` rc 0 (230 checks), `just ios-check` rc 0,
`just arc-check` rc 0 (`names: 162 of 162 found`), `just new-check` rc 0
293 s (`macos-release-stale: native=refused reason="its layout hash is
not this VM's build"`, `c_files=0 clang_or_c_in_script=0`), `just apps`
rc 0 135 s, with `KAJO_SHELL_AOT=1` rc 0 163 s (0 warnings; 16 and 14
`.native.dylib`, 0 `.c.native.dylib`, `apps-aot-dylibs.txt`), `just fuzz
kasm 60` with `KAJO_FUZZ_AOT=1` rc 0 (`libFuzzer build: ok`, 45 738 runs,
the corpus replayed with the lowering at 557 runs a second), the Linux
gate's `build golden vm-tests` rc 0 (`kernels=22 lowered=10`; `tests=536
rows_skipped=1 findings_skipped=1 failed_tests=0`). The native suites
under the sanitizer beside twelve loops (`pretier/native-tsan-load.txt`):
41 tests passed, 0 reports, 12 of 12 loops alive.

### The tier

`KAJO_CHECK_OUT=~/kajo-scratch/cranelift-part-5/check just check` on
52760e5, the final code commit: the core tier (chosen by
`Sources/KajoAOT/`, `Sources/KajoVM/Loader/FuzzEntry.swift`,
`Sources/KajoVM/Native/` and `lower/src/lib.rs`), 22 gates with
`check-tier-test` (gate scripts changed), `check-tier done core failed=0
8745s` (part 4's 10 095 s), every gate `leftover=0`. Toolchain: swift.org
6.4.2 first on PATH (`check/env.txt`). Against
`~/kajo-scratch/cranelift-part-4/check/gates.log`, the gates that changed:
`swift-test-load` 473 s (727; the C compiles and the duplicate lowered
random programs went), `native-golden` 184 s (341; three configurations of
five), `native-kernel-test` 97 s (187; the same), `native-cc` 139 s (130;
the store table's read added, the C compile gone), `linux` 886 s (1638;
the Linux VM tests compiled C with the container's clang before),
`tsan-load` 2844 s (2906), `arc-check` 6 s (62: its `-enable-testing`
build was the one the by-hand run made on the same commit a few minutes
earlier; its output is whole, `names: 162 of 162 found`); the rest within
a few seconds. The test bundles ran 537 VM tests (532 + 3 random + 2
resumed; 543 in part 4, less the nine removed, plus three) and 182
compiler tests, 0 sanitizer reports; the four fuzzers `build=ok` at 0.78
to 3.04 million runs; the Linux pieces 536 tests each, 12 of 12 loops
alive, `kernels=22 lowered=10`, `rows_skipped=1` (the store table's test);
no margin THIN. The aligned A/B against 2f8d8dc: 0.991 to 1.007 at one
worker with instructions 1.000, 0.972 to 1.042 at eight with instructions
0.996 to 1.001, checksums the same. The matrices: 159 rows each, 0
fallbacks; frames missed in the oracle ring rows (7, 7 and 10 of 1200 on
the Mac; 1, 5 and 36 on the iPhone, behind a 21.13 ms scavenge stop, the
phone at "serious" for 131 of 274 thermal readings), the hog rows with the
budget off, and one iPhone `mainload` row under `young=stw` (1 of 1200).

### Not met, not done, not verified

- What the removal takes away (above): the sanitizer's view of generated
  code, a second implementation, the C compiler's warnings.
- The bar's grep reads 9, not 0, the strict way (above: every line is the
  refusal or its test).
- The shells' refusal of `native=c` was built and compiled (`just apps`
  both ways) but no shell was launched with it.
- The distributed `kajo`'s size before is part 4's, measured at other
  paths; no dmg was built here.
- The Linux gate's plain VM piece printed `findings_skipped=0` in the
  tier and 1 in the loaded piece and in the run by hand; the one finding
  left is `MainThreadTests.aTurnOverrunsItsBudgetByAtMostAFifthOfAMillisecond`;
  why the plain count read 0 once was not read.
- The iPhone's oracle ring row that missed 36 frames of 1200 at
  "serious" (1 to 6 in part 4's matrices; 32 once in part 2's): not this
  part's (no VM code changed but the layout constants), seen once.

### Deviations from the brief

- The C-only fields of `AOTOptions` left in the removal's commit, not in
  the move's: removing them in the move would have changed what `kajo
  aot` accepts, which that commit must not.
- The fixture lives at `scripts/native-sends.txt`, not beside the kernels
  (its row in `scripts/check-tier.sh` makes a change of it alone run
  `native-golden`).
- `kajo aot`'s line no longer has `producer=`; nothing read it.
- `KAJO_FUZZ_AOT=1` with no lowering library now stops the fuzzer at once;
  before, the C generator ran and the lowering was skipped quietly.
- The store table's broken variant is a test (`LoweringTests`) and not a
  by-hand switch of `native-cc`: `kajo aot` has no option for a broken
  variant, and a test needs none.
- `theLoweringsSmallFloatPathAnswersAsTheInterpreter` compares the
  interpreter with the lowering with and without its float path; the C
  module's arm had no float path either.

### Open questions (decisions only)

1. Is the fixture of native sends enough in place of the oracle (the
   brief's question 1)? Recommended: yes; it says a count moved, never
   which producer is right, and the interpreter stays the oracle for
   answers.
2. Does the bar's grep allow the refusal's own words (9 lines that say the
   C generator and `--producer` are gone)? Recommended: yes; the refusal is
   what a project from before part 4 meets, and a line that does not name
   what is gone helps nobody.
3. The Linux gate now skips the store table's test (a row of
   `linuxRows`: no `otool` there). Is an ELF form of the store check worth
   a later step? Recommended: not now; the object for Linux is lowered by
   the same code, and the Mac's two targets are checked in every
   `native-cc`.
