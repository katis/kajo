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
