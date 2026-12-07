# Review of the Cranelift lowering (`lower/src/lib.rs`, `Sources/KajoAOT/Lowering.swift`) at 24625bf

Read-only. Nothing was built, run or changed. I read every line of
`lower/src/lib.rs` and `Lowering.swift` against `Sources/KajoAOT/Generator.swift`
(the prelude, `k_store`, `k_send`, the activation, the block activation,
`FunctionBody`, `tables`), `NativeInterface.swift` (every wrapper's signature
and what its `nativeContinue` expects), `NativeBinding.swift`, and the
interpreter's cases where I needed them.

Plainly: I found nothing serious in the code generation itself. The
lowering is a faithful port, instruction by instruction. Every exit flushes
exactly the traced operands, and every entry reloads them. The interface
table's slots and argument orders match `makeNativeInterface`, and the
descriptor matches the Swift mirrors. The findings are a product gap that
waits for part 4, a test gap over the most delicate path, the boundary's
packing and library search, and options that are accepted and then ignored.

## Findings

### lowering.F1: a Cranelift object has no `__DATA_CONST,__kajo_native` section and nothing keeps its descriptor alive, so an app that links it never finds its module

- Where: `lower/src/lib.rs:1562-1584` (the descriptor: `Linkage::Export`,
  no section, no "used" reference), against `Sources/KajoAOT/Generator.swift:773`
  (`__attribute__((used, section("__DATA_CONST,__kajo_native"))) static const
  KModule *const kajo_native_ref = &kajo_native_module;`).
- Invariant: `NativeModule.linkedInMainImage()`
  (`Sources/KajoVM/Native/NativeBinding.swift:66-76`) finds a module linked
  into an app only through that section. The C's `used` pointer is also what
  keeps the descriptor, and through it the whole module, alive under
  `-dead_strip` in a main executable (AOT 2, `docs/modules/aot-product.md`,
  near line 582). A grep for `__kajo_native` finds nothing in `lower/` that
  produces it.
- Failing case: part 4's generated project links the `kajo_native.o` that
  `kajo aot --producer cranelift` writes into a Release app.
  `linkedInMainImage()` answers nil because there is no section, the app
  binds nothing and runs interpreted, and nothing fails. The exported
  `kajo_native_module` is unreferenced in the executable, so it is likely
  stripped along with all the code it names.
- Confidence: certain that the section and the reference that keeps the
  descriptor alive are absent. Likely on the consequences: I did not check
  what the linker's dead stripping does with an exported data symbol in a
  main executable. Nothing breaks today: part 2 ships nothing, and `cc`
  checks only that the descriptor is exported and links into a dylib.
- Test: the `cc` gate's Cranelift row runs `otool -l` on the object (the
  `section()` helper at `scripts/new-check.sh:151` already counts
  `sectname __kajo_native`) and fails on 0. Part 4's `new-check` row links
  the object into the Sample with `-dead_strip` and asserts `native=bound`.
  The fix is a second data object in `__DATA_CONST,__kajo_native` holding a
  relocated pointer to `kajo_native_module` (cranelift-module's
  `DataDescription::set_segment_section`), plus whatever keeps it alive under
  `-dead_strip` (Mach-O's `S_ATTR_NO_DEAD_STRIP`, which `cranelift-object`
  may not expose). Check that before part 4 is briefed.

### lowering.F2: no test drives the lowering's inline store through its barrier, conflict and remember paths, and no broken variant touches the store

- Where: `lower/src/lib.rs:641-696` (`store`). It holds the barrier-word
  test, the `atomic_store` and then the `atomic_load` of the state word, the
  conflict test, the young barrier, and three tail calls that end in
  `continue_cold`. It is reached from `StoreIvar` and `StoreTvSlot`
  (`lib.rs:948-961`). The tests are `Tests/KajoVMTests/Workers/RandomPrograms.swift:75-175`
  (the program generator) and `Tests/KajoVMTests/Native/LoweringTests.swift`.
- Invariant: the post-store check (a seq_cst store, a seq_cst reload, the
  RELOCATING bit), the SATB path while the barrier word is set, and the
  young barrier's remember across nurseries (AGENTS.md: "A post-store check
  needs seq_cst on the store and the following load", "A barrier belongs to
  the slot"). The lowering restates `k_store` in a new shape: its slow halves
  are tail calls that flush `dn` operands and re-enter the cold function
  through the group of `hdr[method]` (`continue_cold`, `lib.rs:1039-1047`).
  That reshaping is where a port goes wrong.
- What the tests reach: the random programs are the only native test run
  under `relocateEveryLiveBlock`, `markingAlwaysOn`, `cycleEveryScavenge`,
  `tinyNurseries` and eight workers. They store into objects only with
  `send at:put: 2`, a special send, so the VM does the store. A grep of
  `RandomPrograms.swift` and `Tests/KajoVMTests/Native/*.swift` for
  `store_ivar`, `store_tv_slot` and `push_tv_slot` finds nothing. The three
  `LoweringTests` programs store into no heap object. The four broken
  variants cover the send count, the poll's flush, the special send's flush
  and the entry's reload. Under the lowering, `store_conflict`,
  `store_barriers` and `remember` are reached only if the golden kernels or
  the kernel tests happen to store an ivar across nurseries or while a
  relocation or a marking cycle runs, at their default configuration.
- Failing case, as edits no gate would see: replace `atomic_store` with a
  plain `store`, or drop the `relnz` term, or flush `d` instead of `dn` in
  the remember path. I expect no gate to fail on the first two.
- Confidence: certain for the test inventory above. I did not read the
  golden kernels' sources or count whether a natural run reaches the three
  paths; a counter of each, printed by the oracle, would say. The C
  generator has the same gap, but its `k_store` restates `storeWithBarrier`
  directly and ran under the sanitized compile. The lowering's store has
  neither.
- Test: a random-program case that stores through an accessor method
  (`store_ivar`) and through a temp vector (`store_tv_slot` in a block that
  writes an outer temp), run in every configuration under both producers.
  Add a broken variant (`LOWER_BROKEN_PLAIN_STORE` or `..._NO_REMEMBER`) that
  must fail the relocation or young verifier there.
- Other paths with no test I found that forces them under the lowering (not
  checked against the kernels): the block activation's fallback (a wrong
  argument count, no room), the activation's overflow path (stack growth from
  a native send), `fail` for a non-Boolean jump and for an invalid ivar read,
  every instruction written with `ext` (more than 255 literals or temps), and
  the primitive activation's fallback frame.

### lowering.F3: the packed words' widths are checked by a panic in one place and not at all in others, so a method past them fails the whole module or resumes at a wrong index

- Where: `lower/src/lib.rs:340-343` (`wpack`, an `assert!`); `lib.rs:758-759`
  (`bw = next << 8 | i.length`, `cw = ri << 32 | d << 8 | argc`), `:794`
  (`c6 = ri << 32 | bw`), `:943` (`ri << 32 | next << 8 | n`) and `:1163`.
  The readers mask the pc to 24 bits (`frame_header` at `lib.rs:1293-1294`,
  `k_overflow`, `k_block_fallback`, the primitive activation). Also
  `depth_at(pc).unwrap()` at `lib.rs:1340` and `:1507`. In `Generator.swift`,
  the C passes `next << 8 | len` and the resume index in two separate 64-bit
  words, and declines nothing for size.
- Invariant: "An operand that fits one byte is checked where it is
  encoded ... Every count a bytecode encodes has a refusal and a test at its
  limit", and "A refusal is a value, not a trap, at a boundary" (AGENTS.md).
  A method the C generator compiles must be compiled or declined by the
  lowering. It must never fail the whole module.
- Failing cases:
  - (a) A method whose bytecodes pass 2^24 bytes, with a special send or an
    `exec` instruction past that pc. `wpack` panics, the panic is caught,
    and `kajo_lower_object` answers 2, "the lowering failed", for the whole
    image. The C producer writes the module.
  - (b) A method past 2^24 whose only instructions past that pc are sends
    and pushes; sends do not go through `wpack`. `next << 8` reaches bit 32
    and is OR-ed into the resume index in `c6`, and the callee's
    `frame_header` masks the caller's pc to 24 bits. The frame gets a wrong
    caller pc and a return resumes at a wrong resume entry, with no refusal.
  - (c) Facts with a resume or hot pc whose traced depth is -1. The C writes
    -1; the lowering panics.
- Confidence: certain on the code. A real method of 16 MiB of bytecodes is
  unlikely (no compiler emits one, though large objects make it storable),
  so in practice only hostile or wrong facts reach this. The `x` field (14
  bits) and the depths (13 bits) are safe: `max_stack > 4096` is declined,
  and non-extended operands are one byte.
- Test: a facts text with a method whose `code_len` is 2^24 + 16 and a send
  at 2^24. The lowering must answer success with that method declined: add a
  decline reason, "code longer than 2^24", in `lower_all` beside
  `max_stack > 4096`, and the same in `AOTGenerator.declineReason` so the two
  producers agree. Add a unit test of `wpack` at each field's limit plus one.

### lowering.F4: `kajo aot --producer cranelift` loads `libkajo_lower.dylib` from the current directory when `kajo` is run from PATH

- Where: `Sources/KajoAOT/Lowering.swift:69-86` (`libraryPath`). The second
  candidate is "beside the running executable", computed from
  `CommandLine.arguments.first` with `URL(fileURLWithPath:)`. The last is
  `fm.currentDirectoryPath + "/.build/lower/release/..."`. The library is
  `dlopen`ed and its code runs in `kajo`'s process (`nativeLibrarySymbol`).
- Invariant: the trust-boundary rules of AGENTS.md ("A place the host
  writes is decided by the host"; "when an operation of a boundary takes a
  path ... from the less trusted side, ask whose decision it is"). Here a
  directory's contents decide which code `kajo` runs.
- Failing case: `kajo`, installed from the dmg and run from a shell as
  `kajo aot --producer cranelift image.img -o out`. argv[0] is `kajo`, a
  relative name, so "beside the executable" is `$PWD/libkajo_lower.dylib`,
  and failing that `$PWD/.build/lower/release/libkajo_lower.dylib`. A file
  with that name in a downloaded project or a downloads folder is loaded and
  run. The only check is that its `kajo_lower_abi` answers 1.
- Confidence: likely. That shells pass the typed name as argv[0] is
  standard; I did not run it. The risk is low today: nothing ships the
  lowering, and part 4's generated project is project code anyway. It
  matters once the dmg's `kajo` has the producer.
- Test: a `libraryPath` unit test with `executable: "kajo"` and a current
  directory holding a planted file must answer nil. Resolve the executable
  with `_NSGetExecutablePath` or `Bundle.main.executablePath` rather than
  argv[0], and drop the current-directory candidate (the tests already have
  `NativeTest.lowerLibrary` from `#filePath`).

### lowering.F5: the Cranelift producer silently ignores every generator option except the subset, and its run line names only the subset

- Where:
  - `Sources/KajoAOT/Lowering.swift:113-121, 127-144`: only `subset` and the
    `LOWER_*` flags reach the library.
  - `Sources/kajo/main.swift:371-392`: `AOTOptions.parse` parses and accepts
    `--hot`, `--send-helper`, `--shared-tails`, `--cold-minsize`,
    `--return-marker`, `--no-inline-stores` and `--no-inline-closures`, and
    the line prints `options=` from the `--subset` part only.
  - `Tests/KajoVMTests/Native/NativeSupport.swift:24-32, 66-71`:
    `KAJO_AOT_OPTIONS` applies to `lowered(for:)` and enters its cache key,
    but changes nothing in the object.
- Invariant: "A switch nobody ran is a switch nobody tested ... check that an
  A/B switch switches before believing a null result" (AGENTS.md).
  Deviation 4 of the as-built says the levers are part 3's; it does not say
  that they are accepted and ignored.
- Failing case: `KAJO_NATIVE_PRODUCER=cranelift KAJO_AOT_OPTIONS="--full"`,
  or `--no-inline-stores`, or `kajo aot --producer cranelift --hot none`.
  Each runs the one configuration the lowering has, and reads as the named
  one. An A/B of a part 3 lever, run before the lever is built, reads "no
  difference".
- Confidence: certain on the code.
- Test: until part 3 builds them, `kajo aot --producer cranelift` refuses
  any option other than the subset and `--no-lower-verify` with a line, and
  `NativeTest.options` fails the same way under the lowering.

### lowering.F6: no gate checks the instructions the lowering emits for the post-store check and the heap loads, so the orderings rest on Cranelift's documentation alone

- Where: `lower/src/lib.rs:656-667` (`atomic_store` and `atomic_load` with
  `MemFlagsData::trusted()`), and every heap, header, state-word and flag
  load (`ld` and `ld32`, `lib.rs:370-378`). These are plain `load`s with
  `trusted()`, where the C uses `__atomic_load_n(..., __ATOMIC_RELAXED)`
  (rule 9, in the prelude of `Generator.swift`).
- Invariant: "What the language does not promise, a gate asserts on what the
  compiler emits" (AGENTS.md; `just arc-check`'s fifteen atomics probes for
  Swift). For the C producer, clang's `__atomic` builtins are the promise.
  For the lowering:
  - Cranelift documents `atomic_store` and `atomic_load` as sequentially
    consistent. Today they are `stlr` and `ldar` on aarch64, which is what
    the house rule needs.
  - A plain `load` with `trusted()` (aligned, notrap, not readonly) is one
    `ldr` and is not hoisted or speculated.
  - Cranelift's alias analysis may forward or reuse a plain load of the same
    address when no store, call or atomic sits between the two: for example
    two `push_ivar` of one receiver, or the state word read in `body_of` and
    again in `store`. I found no case where this reuse breaks a protocol.
    The store's address is always computed from the `e1` it compares, and a
    reused slot or state read is just an earlier read, which a relaxed load
    allows.

  The problem is that nothing would notice if a Cranelift update lowered
  `atomic_store` differently, or if an edit dropped the `atomic_` from the
  lowering's `store`.
- Confidence: possible (a missing check, not a bug).
- Test: `cc`'s Cranelift row disassembles the object (`otool -tV`) for one
  method with a `store_ivar`, and asserts `stlr` followed by `ldar` on the
  state word's address in its hot function, as `arc-check` does for the
  Swift probes. Together with F2's broken variant, this makes the ordering a
  checked property.

### lowering.F7: a fall-through to a pc with no block, like any planning bug, becomes a runtime trap where the C producer fails to compile

- Where: `lower/src/lib.rs:971-976` (`trap(user 1)` when `next` has no block
  in the function) and `:1346-1365` (the cold function's default
  `trap(user 2)`; the C has a `__builtin_trap()` there too). In the C, a
  fall-through to a missing label (`goto L<next>` with no `L<next>:`) is a
  compile error.
- Invariant: a producer's bug is found when the module is made, not when a
  user's program reaches the path.
- Failing case: a future change to `Plan::region`, or to the verifier's
  traced depths, that leaves `next` out of a hot region. The module is made
  and bound, and the Process dies with SIGTRAP only when it runs that path.
- Confidence: possible; I could not construct such a case today.
- Test: in `define_body`, refuse (a panic, caught and answered 2) when an
  instruction that does not end its block has a `next` outside the region,
  instead of emitting the trap.

### lowering.F8: an empty facts array hands a null pointer to `slice::from_raw_parts`

- Where: `Sources/KajoAOT/Lowering.swift:178-181`
  (`text.baseAddress.unsafelyUnwrapped` is nil for an empty array, and is not
  checked in an optimized build) and `lower/src/lib.rs:1655`
  (`std::slice::from_raw_parts(facts, len)` requires a non-null pointer even
  when `len` is 0).
- Invariant: the boundary item of the brief ("every way hostile or truncated
  facts ... can corrupt memory or be read as success").
- Failing case: `AOTLowering.object(facts: [], flags: 0, to: ...)`, the
  tests' seam. This is undefined behaviour on both sides. `facts(...)` itself
  never produces an empty text, so only the seam reaches it.
- Confidence: certain on the code; the impact is low.
- Test: `refusal("")` in `theLoweringRefusesWhatItCannotRead`, answered "do
  not start with their version line". Guard `facts.isEmpty` in Swift and
  `facts.is_null()` in Rust.

## Read and found nothing

1. **Instruction by instruction.** I checked every opcode against
   `FunctionBody.instruction` and the prelude:
   - the pushes, `store_temp`, `pop`, `dup`, and `push_int`'s tag;
   - `send`: the flush, the poll, the count, the probe with
     `(sel >> 4) ^ cls` masked, and the activation's word;
   - the three returns by lookup: the empty context, the caller's group at
     `ntab + method + 8`, `rx` at group offset 32, the resume table entry,
     `fp[0] = v` and `nreturns`;
   - `jump` and the two conditionals: the poll on backward targets with `d`
     and `d - 1`, and the non-Boolean `fail` with `1 << 8 | length`;
   - `add`, `sub` and `mul`: the same tag test and overflow builtins, and
     `| 1` after `mul`;
   - the six comparisons on tagged words, `identical`, `not_identical`,
     `is_nil` and `not_nil`;
   - `at`: class `Array` and an unsigned bound;
   - `value`, `value1` and `value2`: the tag, the class, the bound method,
     the frame base and the word;
   - the five special-only opcodes;
   - inline `push_ivar`, `push_tv_slot`, `store_ivar` and `store_tv_slot`,
     with the same guards and refusals (`fail` for the reads, `exec` for the
     stores);
   - everything else through `exec`, with the VM's own continuation pc. This
     includes the extended forms; `ext` is never an instruction of its own,
     because NativeInput folds it.

   The `Plan` (hot, resume, `activates`, `region`) is the C's with
   `inlineClosures` on. The mnemonics in `op_of` match `Opcode.mnemonic` one
   for one. The activations (plain, primitive, block) match line for line,
   including the room checks and the frame header's tagged offsets.
2. **The frame at every exit and entry.** Every exit flushes exactly `d`
   (`dn` for the store's three halves, which come after the instruction) and
   hands the wrapper `hdr + (hw - 1 + d)` words. Every continuation reloads
   the depth the facts trace at its pc: `d - 1` plus `a` in a hot function,
   `d` in the cold one. No value lives in a register across a VM call; where
   the C keeps its locals across the store's VM calls, the lowering's store
   halves continue from the frame. The pcs that `nativeContinue` expects
   match the pcs the shared functions continue at.
4. **Stores and barriers**, apart from F2 and F6: the read-only and bytes
   bits in one mask, the barrier word at `W_FLAG + 4 * FLAG_BARRIER_WORD`,
   the body computed from the `e1` just loaded, the conflict test, the young
   test (`OOP_TAG_MASK`, the young bit, the nursery xor), and the arguments
   of the three VM calls.
6. **Polls and counts.** Every backward jump polls before it leaves or
   loops. Every send polls after the flush and counts once on every path
   (inline, `k_poll_send` then `k_send_rest`, and the miss). No loop runs
   without a poll.
7. **The descriptor and the tables**, apart from F1: `KModule` is 112 bytes,
   `KGroup` 56 and `KResume` 16, with every field at the mirrors' offsets.
   The groups are sorted by `(h0, h1)` as the binary search needs. `rx` and
   `dp` hold -1 where the C writes it. Every function and table pointer is
   relocated, and MAGIC and the layout hash come from Swift's constants.
8. **The boundary**, apart from F4 and F8: every parse error is a refusal
   with a reason. Every out-of-range index in hostile facts is a Rust panic
   inside `catch_unwind` (the release profile has `panic = "unwind"`),
   answered 2. The report is written only on success and matches the 64
   bytes Swift allocates. The message is NUL-terminated within its capacity.
9. **Integer arithmetic.** The immediates are bit patterns of the same
   values the C folds. The lowering uses `sshr` where the C untags signed
   and `ushr` where it shifts unsigned. `rx` is sign-extended and the resume
   pc zero-extended. The arithmetic `sel >> 4` differs from the C's logical
   shift only in bits the cache mask drops.

## Not read

- `scripts/native-check.sh`'s oracle and `scripts/lower-build.sh`; I know
  them only from the module doc.
- The golden kernels' and the kernel's sources, so F2's "natural reach" is
  not counted.
- `NativeLayout.swift` beyond the instruction type and the relocating bit.
- Cranelift's own source. My claims about its alias analysis, its lowering
  of `atomic_store`, and dead-strip support in `cranelift-object` come from
  what I know of it, not from reading it here.
