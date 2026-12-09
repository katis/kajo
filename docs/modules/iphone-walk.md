# The iPhone's speed on `walk`: what a native send to a primitive costs

## Status

Brief, 2026-12-09, by the main session while the owner was away ("Keep
working on this, independently"). The owner, 2026-12-08, on decision 82's
first question: "we can work on the iPhone speed when the other work is
done". The other work is done (decisions 83 to 90), so this is the next
planned module in the owner's order, which `docs/PROCESS.md` lets start
without asking. Part 1 measures and builds nothing; parts 2 and 3 are
written here as proposed and are revised from what part 1 prints before
any agent starts them. Part 1 is done (2026-12-09, decision 91, "Part 1
as measured" below), and "Parts 2 and 3 as revised after part 1" at the
end of this file is what a build agent builds. Parts 2 and 3 are built
and measured (2026-12-09 and 10, decision 92, "Part 2 as built" and
"Part 3 as measured" below); the module is done. The owner may reverse
the choice to start, and each choice below.

## What it is

Release native code is slower than interpreted on one kernel on one
device: `walk` on the iPhone 13 Pro, by 8 percent (decisions 80, 82 and
83). The records put it down to the core's clock, which runs 5 to 8
percent slower under native code there, "a reason no producer changes".

A look by the main session before this brief says there is also a reason
a producer can change. On `walk` native code executes about a quarter
more instructions than the interpreter, on the Mac and on the iPhone
alike. It wins time on the Mac only because the kernel waits on memory
and the extra instructions fit under the misses. 62.9 million of the
kernel's 96.5 million sends are sends to primitive methods (`at:`,
`at:put:`, `basicNew`, `//`, `\\`), and a native send to a primitive
leaves native code, runs the VM's own invoke and comes back through the
resume table.

The module finds where the extra instructions are, makes a native send to
a primitive cost no more than the interpreter's where a lever passes a
rule written first, and then reads `walk` on the devices again. It also
says, with numbers, what is left of the clock's part, and puts the return
helper's question (decision 83's question 1, "not now", to be decided
again with this work) to the owner at its end. It does not build that
helper.

## What is known (check these before building on them)

- **The Mac, 1 worker, product code of 9dbd6f3** (the head dec159d
  changes no product file), `.build/release/kajo`, three launches an arm
  one after another, medians (`~/kajo-scratch/iphone-walk/look/`, the main
  session, 2026-12-09; the machine was not checked for quiet):

  | arm | ms | instructions | cycles | native sends |
  |---|--:|--:|--:|--:|
  | interpreted | 3585.1 | 26.84e9 | 12.25e9 | - |
  | native, the product's configuration | 3388.9 | 33.83e9 (1.260) | 11.52e9 (0.940) | 75 501 583 |
  | native, `--full` | 3328.7 | 32.98e9 (1.229) | 11.27e9 (0.920) | 96 473 107 |

  Every launch: `sends=96473107 primitiveCalls=62918668`, the checksum
  the published one. The excess is 6.99e9 instructions in the product's
  configuration: 111 for each primitive call if all of it is theirs, 72
  for each send.
- **The iPhone 13 Pro, 2026-12-07, five launches an arm at "nominal"**
  (`~/kajo-scratch/cranelift-part-3/device/walk-iphone-table.txt`; the
  trees of that day, the C generator still there):

  | arm | ms | instructions | cycles | IPC | clock, GHz |
  |---|--:|--:|--:|--:|--:|
  | interpreted | 3642.5 | 2.726e10 | 1.153e10 | 2.37 | 3.12 to 3.23 |
  | the C product | 3957.4 (1.086) | 3.218e10 (1.180) | 1.166e10 (1.011) | 2.76 | 2.92 to 3.06 |
  | the C generator, every method | 3668.7 (1.007) | 3.077e10 (1.128) | 1.107e10 (0.961) | 2.78 | 2.95 to 3.04 |
  | the lowering's product | 4005.9 (1.100) | 3.388e10 (1.243) | 1.187e10 (1.029) | 2.85 | 2.92 to 3.04 |

  The arm with the fewest instructions had the fewest cycles and was
  level with the interpreter in time. On the phone instructions do become
  cycles on this kernel; on the Mac they did not.
- The size part's rows (decision 83): `walk` 1.080 of interpreted for the
  lowering's product on the iPhone, at "serious" for half the block.
- **The iPad Pro**: `walk` lands in one of two launch modes 16 percent
  apart at equal instructions and clock (decision 82: 5044 against 5835
  ms; three slow launches of eighteen). Not explained. `AGENTS.md` has
  the same shape for a single latency-bound thread on an idle iPhone
  performance cluster, removed there by a thread that waits in `wfe` on
  the other performance core.
- **How a native send reaches a primitive** (read by the main session,
  not measured): the send's cache probe finds a method with no native
  code; `k_send_rest` (or `k_send` in a cold function) calls the
  VT_INVOKE wrapper `nativeInvoke` (`Sources/KajoVM/Native/
  NativeInterface.swift`), which builds the interpreter's registers
  (`regsAt`, `nCode`), runs `invoke`, so `primitiveSend` and
  `primitive(prim, m, call)`, and comes back through `nativeContinue`,
  which finds the continuation at `pc` in the resume table. The
  interpreter's send reaches the same `primitiveSend` from `invoke` with
  its registers already in place and continues at the next bytecode.
- Since decision 90 `primitiveSend` stores and clears
  `Worker.primitiveMethod` around every primitive. Any path that runs a
  primitive without `primitiveSend` and can stop owes the same hold.
- The fixture `scripts/native-sends.txt` holds each kernel's native
  sends; `native-cc` holds the product module's text under 3 529 637
  bytes on the kernel image (the text is 3 448 660) and reads every store
  the lowering emits.
- The lowering already has an inline path of this kind: the SmallFloat
  path beside a float literal (decision 82), with its own counter
  (`nativeFloatAnswers`, decision 83). It cost `arith` 20 to 24 percent
  in its first three shapes, through register allocation.

## Starting positions (to be measured in part 1; say where one was wrong)

1. The excess instructions on `walk` are in sends to primitive methods,
   not in sends between native methods, polls or returns.
2. Per primitive send, the excess is the way out and back (the wrapper's
   registers, `invoke`'s reading of the method, `primitiveSend`'s save,
   `nativeContinue`'s lookup and the resume function's entry), not the
   primitive.
3. The sends that cross engines in the product's configuration (21
   million on `walk`) cost about 40 instructions each (1.260 against
   1.229).
4. The same excess shows wherever primitive sends are frequent: in the
   Smalltalk kernels and in the kernel's tests, whose native run was only
   15 percent faster than interpreted (decision 79).
5. On the iPhone a native `walk` with no more instructions than the
   interpreter's is no slower than interpreted in time, whatever the
   clock does.
6. The clock runs slower under native code for every kernel on the
   iPhone, not for `walk` alone; `walk` shows it because native code wins
   nothing else there.
7. A lever exists that costs no other kernel more than the spread and
   keeps the module under its size ceiling. Candidates, none measured:
   a shared helper that runs a primitive from native code without
   building the interpreter's registers and continues without the resume
   table; the primitive's number kept beside the cache line so the way
   out skips `invoke`; an inline `at:` and `at:put:` for a pointer Array
   in hot functions.
8. The iPad's two launch modes on `walk` are the idle-cluster regime and
   a thread waiting on the other performance core removes them.

## Parts

### Part 1: measurements; nothing of the product is built

1. The table on the Mac at 1 worker, for the twelve kernels of
   `native-golden` and the kernel's tests: time, instructions, cycles,
   sends, primitive calls and native sends, interpreted, in the product's
   configuration and with `--full`; five launches an arm, the arms
   interleaved, the fastest launch beside each median, what ran beside
   the run at its start and its end. Positions 1, 3 and 4.
2. Where the instructions of one primitive send go, natively and
   interpreted: the path read in the release disassembly and counted
   (the functions named, the instructions on the path taken), then
   checked against the table by counts taken in a scratch build (calls of
   each wrapper, primitive calls by number). Position 2.
3. Each candidate lever of position 7 bounded with a cheating build
   before any is designed: a scratch patch that takes the cost away
   without being right for every program (for example a wrapper that
   skips what the lever would skip, on kernels where that is safe), on
   the twelve kernels, with the text bytes of the kernel image's module
   beside each. The patches are kept in the scratch directory and never
   committed.
4. The devices' baseline on the starting commit, the iPhone and the iPad:
   `walk`, with `fib` and `sends` as controls, interpreted and native
   from one bundle (`KAJO_SHELL_AOT=1`, the shells' `native=0|1`), ten
   launches an arm, interleaved, each launch with its time,
   instructions, cycles, clock and thermal state. Then the same ten
   launches of `walk` on the iPad with a thread waiting on the other
   performance core, if the shell has a way to ask for one without a
   product change; if it has none, say so and leave position 8.
   Positions 5, 6 and 8.
5. The rule for parts 2 and 3 (`rule.txt`, with its time), written after
   items 1 to 4's control arms and before any lever's number is read:
   which arm measures the spread, what "costs" and "near" mean, how much
   text a lever may add, and what the devices must read for "no slower
   than interpreted".
6. "Part 1 as measured" at the end of this file, with recommendations
   for parts 2 and 3 as recommendations, not as edits of the brief.

### Part 2 (proposed): the lever, on the Mac

Step 0, from decision 90: `doesNotUnderstand`'s handler held across its
two allocations, with a forcing test that fails on the starting commit
first, and the seam `VM.forwardMethods` given its roots and the refusal
it lacks. Then the lever or levers the rule chose, each with its tests
before its code, a counter of its own on the run line, its broken
variants, the fixture and the size ceiling moved in the same commit with
the reason, and the core tier.

### Part 3 (proposed): the devices

The rows of part 1's item 4 again on the final commit, both devices, by
the rule; the return helper's question with the numbers of both parts.

## Tests

Part 1 adds none to the suite. For part 2, as proposed: the random
programs reach each new path, shown by its counter; every primitive the
lever handles is called with minVal, maxVal, -1, 0 and count + 1 through
it (`ExtremeIntegerTests`' rule); a read of a slot goes through the weak
keep-alive barrier and a store through the post-store check, each with a
test that holds the state; a path that can stop holds what it uses.

## The bar

For part 1: every number has its file and its commit; the rule's time is
before the first lever's number; each starting position is said held,
wrong or not decided, with the line that says so; no file under
`Sources/`, `lower/`, `scripts/` or `Tests/` is changed in a commit; the
devices are left with the repository's own shell.

For parts 2 and 3, as proposed and to be revised: `walk` natively no
slower than interpreted on the iPhone by the rule; no kernel costs on the
Mac or the devices; `interpret` identical instruction for instruction;
the core tier `failed=0`.

## Rules of the house that bind here

- `docs/PROCESS.md`, all of it. The devices are driven only through the
  repository's scripts and never while anything else measures.
- A device comparison is interleaved in one bundle, read in cycles and
  instructions beside milliseconds, with each launch's clock and thermal
  state; wait for "nominal" between blocks or say the state of each. A
  kernel known to spread gets ten launches, and three is a draw.
- Lines from a device's console end in a carriage return.
- Bound a lever with a cheating build before building it; state the rule
  that will choose before the numbers are read, and name in it the arm
  that measures its spread.
- A geometric mean over kernels is said with and without its outlier.
- Fewer instructions is not no cost, and a path that is rarely taken
  still costs the common path its registers: read cycles, and read the
  disassembly of what changed.
- Under Cranelift a shared helper that holds an ordinary call saves its
  registers on the fast path too; where a lever sits decides its price.
- A measurement's record says what ran beside it.
- A premise in this brief is a starting position until part 1 has its
  line; say where the brief was wrong.

## Not in this module

The return helper and the send helper everywhere (decision 83; asked
again at the end, not built). Compiling in the process. Any change to
thread priority, a spinner or `wfe` in the product. The interpreter's
own send path, except step 0's hold.

## Deliverables

Part 1: "Part 1 as measured" in this file, the scratch directory
`~/kajo-scratch/iphone-walk/` with the rule, the tables, the patches and
every raw row, and a hand-back that is a map of those files.

## Open questions

Build the recommended option of each; these are decisions only.

1. Is "no slower than interpreted on `walk` on the iPhone" read in time
   or in cycles? Recommended: in time, the median of ten interleaved
   launches at "nominal", with cycles, instructions and the clock beside
   it; the clock's part is then said, not excused.
2. May a lever grow the product module's text? Recommended: up to 2
   percent, moving the ceiling in the same commit; more is put to the
   owner with its numbers.
3. Does a primitive answered inside native code count as a native send
   in the fixture? Recommended: yes, the send's count is unchanged, and
   the new path has a counter of its own.
4. The return helper (decision 83: the module from 1.51 to 1.32 of the C
   product's text for 1.5 percent by the geometric mean and 5 to 7
   percent on `fib`): asked again at this module's end with its numbers
   beside the lever's. No recommendation yet.

## Part 1 as measured

Built by part 1's build agent on 2026-12-09 from the starting commit
babd9a3 (product code of 9dbd6f3), nothing of the product changed. Raw
files are under `~/kajo-scratch/iphone-walk/` and are named relative to it.
Toolchain: swiftly's swift.org 6.4.2 first on PATH (`part1/env.txt`); the
release `kajo` of the repository and its lowering (`part1/build-main.txt`).

### Not met, or weaker than asked, said first

- **Item 2's count by stepping was not made.** lldb sat at 0 percent CPU at
  launch for three minutes, twice, with nothing printed; it was taken to
  wait on a debugging authorization prompt, killed by pid and not answered
  (`part1/notes.txt`). The path is counted by reading the disassembly
  (within a few instructions), and per send by micro kernels and counters.
- **The two levers that gain most need more text than the rule allows.**
  The shared primitive helper's ceiling adds 4.9 percent of the kernel
  image module's text, inline `at:` 3.8 percent, both together 10.2; the
  rule allows 2 percent and puts more to the owner (rule T1).
- **Position 8 is not decided.** No `walk` launch of the iPad's block
  landed in the slow mode (0 of 20), and the shell has no way to start a
  thread that waits on the other performance core without a product
  change.
- **Position 5 is not decided.** No build with fewer native instructions
  than the interpreter's ran on a device in part 1.
- **The Mac was not quiet.** The item 3 run started beside
  `corespotlightd` at 150 percent of a core, and the run's own spread was
  s = 0.037 in milliseconds (cycles 0.010). Six micro-kernel launches ran
  beside the first item 1 run by mistake; that run is kept apart
  (`part1/item1/raw-run1-overlap.txt`) and item 1 was run again whole.
- **Two cheating arms are not sound.** With no save the primitive helper
  crashed or answered wrong on `alloc` and the kernel tests; with a partial
  save on the kernel tests. They are dropped there by rule M3.
- **P over F on `walk` is not located.** P executes 0.84e9 instructions
  more than F (40 for each of the 21 million sends P leaves to the VM),
  but the micro kernels give the two routes the same cost per send.
- The interpreted arms of the kernel's tests print no send or primitive
  counts; that row is read in time, instructions and cycles of the whole
  process.

### Item 1: the table on the Mac (`part1/item1/table.md`, `raw.txt`)

`.build/release/kajo`, 1 worker, five launches an arm, I, P (`kajo aot`'s
defaults) and F (`--full`) rotated each run; 17:36:51 to 17:43:53; beside
it only `lghub_updater` and `lghub_agent` (14 to 26 percent of a core) and
`trustd`. Every checksum and send count is the interpreter's.

| kernel | P/I ms | P/I instr | P/I cycles | F/I instr | excess per primitive call (P) | per send (P) |
|---|--:|--:|--:|--:|--:|--:|
| walk | 0.947 | 1.260 | 0.948 | 1.229 | +111.0 | +72.4 |
| sends | 0.575 | 0.889 | 0.573 | 0.889 | -74.6 | -37.3 |
| alloc | 0.744 | 0.988 | 0.744 | 0.988 | -12.4 | -4.1 |
| fib | 0.300 | 0.588 | 0.297 | 0.588 | - | -87.4 |
| closures | 0.525 | 0.698 | 0.523 | 0.698 | -288.0 | -286.8 |
| kernel tests | 0.953 | 1.057 | 0.898 | 0.941 | - | - |

The other six kernels read 0.12 to 0.30 of I in time and 0.15 to 0.50 in
instructions. `walk` is the only kernel where native code executes more
instructions than the interpreter. The brief's Mac numbers hold: P 3399.7
ms (fastest 3380.9) and 33.83e9 instructions, F 32.99e9, I 26.84e9. The
kernel's tests: P 4.7 percent faster than interpreted in wall time with 5.7
percent more instructions; F 15.8 percent faster with 5.9 percent fewer.

### Item 2: where one primitive send goes (`part1/item2/reading.md`)

Micro kernels (`micro/*.kasm`, 20 million iterations, `micro-table.md`):
a primitive send costs 237 to 295 instructions interpreted and 399 to 449
natively, +154 to +167 for `\\`, `at:`, `at:put:`, `basicNew` and
`class` alike, in P and F alike. A send between native methods costs 116
natively against 127 interpreted. At +154 to +167 the 62.9 million
primitive sends of `walk` are 9.7e9 to 10.5e9 instructions; the rest of
the kernel saves 2.7e9 to 3.5e9, which leaves the table's 6.98e9.

By reading the release disassembly (`part1/item2/disasm/`), the native way
out and back for a successful `\\`: the inline send about 45 instructions,
the primitive method's activation `kn_A` (5 registers saved and restored, an
ordinary call, `kgo`, `resume_entry`) about 42, `nativeInvoke` about 75
(the prologue, `nCode` and then `regsAt` reading the method's bytecodes
again, `invoke`'s state word), `primitiveSend` as the interpreter runs it,
`nativeContinue` about 50 (the stepping check, 6 dependent loads, and
`nativeResume`'s table walk, about 30, before it answers "go on"), the
resume function 3 to 8. About +180 against the interpreter's 25 for its
inline send, where the micro kernels measure +154 to +167.

The counting build (`patches/count.diff` on babd9a3, `part1/item2/
counts.txt`): on `walk` in P 41 947 144 primitive sends go through the
activation and VT_INVOKE and 20 971 524 (every `at:`, which the subset
leaves to the VM) through `k_send_rest` and VT_SEND_SLOW; nativeContinue
answers "go on" 41 947 144 times and a function 20 971 524 times. By
number: `at:` 20 971 524, `at:put:` 4 196 352, `basicNew` 4 194 305,
`basicNew:` 2049, `//` 12 582 916, `\\` 20 971 522; 62 918 668 in all, the
run line's count. In F all go through VT_INVOKE.

### Item 3: the levers bounded (`part1/item3/table.md`, `walk-vs-I.txt`)

One cheating build, `patches/lever.diff` (on babd9a3; `lever.py` applies
it), every lever behind a switch: the cache line gains the method's
primitive number (filled by `lookupMiss`; every arm of the build, the
control included, has the 32-byte line); `KAJO_CHEAT_LOWER` chooses the
lowering's levers and `KAJO_CHEAT_VM` the VM's. Arms: I, the control C and
C2 (lever off), H, Hs, Hn, A, AP, B, N, HA; five rotated runs, 18:06:50 to
18:27:33. The rule (below) was written at 18:04:37, before the first lever
number (the smoke run's checksums at 18:05:59, the run at 18:06:50).

| arm | what it does and trusts | walk ms/C | walk instr/C | walk cycles/C | walk instr over I | costs (S2) | near | geomean ms/C (without the largest) | kernel image text over C |
|---|---|--:|--:|--:|--:|---|---|--:|--:|
| H | a native send whose cache line names a primitive tail-calls a shared `k_prim`, which saves the registers, runs `primitive(n)` and continues at the send's continuation function: no `invoke`, no `nativeContinue`, no resume table. Trusts: no primitive method hold (decision 90), a failure redoes the send through `invoke` | 0.824 | 0.664 | 0.827 | 0.844 | none | st-closures | 0.917 (0.908) | +4.9 % |
| Hs | H with a save of sp, fp and hdr only | 0.812 | 0.629 | 0.815 | 0.799 | none | fib, st-sends, st-closures | 0.907 (0.897) | +4.9 % |
| Hn | H with no save | 0.808 | 0.610 | 0.808 | 0.775 | dropped: `alloc` and the tests fail | fib, st-closures | 0.909 (0.898) | +4.9 % |
| A | `at:` inline in hot functions when the cache line names primitive 1 (pointer, not bytes, SmallInteger index in range; no weak keep-alive barrier) | 0.860 | 0.762 | 0.861 | 0.969 | none | st-sends | 0.914 (0.905) | +3.8 % |
| AP | A and `at:put:` inline when no barrier, no remember and a clean post-store check (else the send) | 0.867 | 0.767 | 0.870 | 0.975 | none | st-sends, st-closures | 0.912 (0.903) | +5.5 % |
| B | the activation passes its primitive number; `nativeInvoke` calls `primitiveSend` directly (no `regsAt`, no `invoke`) | 0.984 | 0.980 | 0.986 | 1.246 | none | none | 0.988 (0.985) | +0.0 % |
| N | `nativeContinue` answers "go on" for the same frame at the expected pc before the stepping check and `nativeResume` (unsound under unbinding and stepping) | 0.968 | 0.960 | 0.970 | 1.221 | none | none | 0.951 (0.946) | +0.0 % |
| HA | H and AP | 0.784 | 0.556 | 0.787 | 0.707 | none | fib, st-sends, st-closures | 0.869 (0.857) | +10.2 % |

The control: C2 over C 0.987 to 1.000 in medians, s = 0.0367 in ms and the
floor 0.010 in cycles. The control's text, 3 433 404 bytes, is 15 256 less
than the starting commit's 3 448 660: the 32-byte cache line makes the
probe's index a shift. Every lever arm's checksums and send counts are the
interpreter's but Hn's on `alloc` and the tests and Hs's on the tests.
AP's `at:put:` falls back on `walk` in nearly every store (the stored WNode
is young and the chunk is old: a remember), so AP is A there. On the other
kernels H reads `sends` 0.726, `alloc` 0.817 and `closures` 0.715 of C, A
`sends` 0.399, N `st-closures` 0.728 and `closures` 0.911. By the rule:
H, Hs, Hn, A, AP and HA gain on `walk` and cost no kernel, but pass T1
only with the owner's word; B and N cost nothing and add no text but do
not gain on `walk` by S3 (N: ms 0.968 against 1 - s = 0.963, instructions
0.960). The near kernels were not run a second time: no lever is built in
part 1. The disassembly of what the cheats changed was not read.

### Item 4: the devices' baseline (`part1/item4/`)

One bundle built with `KAJO_SHELL_AOT=1` through `scripts/device.sh build`
from the starting commit (`build-iphone.txt`, `build-ipad.txt`), I against
`native=1`, ten interleaved launches an arm, `walk`, `fib`, `sends`.

| device | kernel | N/I ms | N/I instr | N/I cycles | N/I clock | thermal |
|---|---|--:|--:|--:|--:|---|
| iPhone 13 Pro (17:55:55 to 17:58:48) | walk | 1.090 | 1.259 | 1.035 | 0.947 | 19 nominal, 1 nominal>fair |
| | fib | 0.314 | 0.588 | 0.300 | 0.964 | 18 nominal, 2 fair |
| | sends | 0.493 | 0.893 | 0.459 | 0.931 | 18 nominal, 2 fair |
| iPad Pro (18:00:19 to 18:04:16) | walk | 0.952 | 1.260 | 0.952 | 1.000 | all 60 nominal |
| | fib | 0.274 | 0.588 | 0.269 | 0.980 | |
| | sends | 0.522 | 0.893 | 0.519 | 0.996 | |

iPhone `walk`: I 3686.3 ms (3571 to 3768), N 4017.4 (3930 to 4104); the P
cluster ran I at 3.00 to 3.23 GHz and N at 2.85 to 3.07, and both fell
through the block (`table-iphone.md` per launch). iPad `walk`: I 5397.8 ms
(5386 to 5474), N 5140.1 (5083 to 5208), both arms at 2.48 to 2.49 GHz, no
launch in the slow mode (by rule D4's 1.08 of the fastest: 0 of 10 an
arm). Beside both runs only `lghub_updater` and `lghub_agent`. Afterwards
the repository's plain shell was built and installed on both devices
(`restore.txt`: "device.sh: built KajoShell Release in 64s, installed
dev.katajamaki.kajo.shell" and 65 s, rc 0 each).

### Item 5: the rule (`rule.txt`, `rule-time.txt` 2026-12-09 18:04:37)

Written after item 1's run (ended 17:43:53) and item 4's (ended 18:04:16),
before the first lever number. In short: on the Mac a lever is read
against two control arms of its own build in the same rotated run; s is the
largest C2/C difference over the twelve kernels in ms and s_c in cycles,
each at least 0.010; a lever costs a kernel above 1 + s in ms and 1 + s_c
in cycles, is near in one of them or within 0.005, and near gets one second
run; it gains on `walk` below 1 - s in ms and 0.98 in instructions; it may
add 2 percent of the product module's text; on the devices "no slower than
interpreted" is the median of ten interleaved launches in time within the
I arm's half-range on `fib` (at least 0.010), cycles and clock beside it,
and the iPad's slow mode counted per arm.

### The starting positions

1. **Held.** The excess on `walk` is in primitive sends: +154 to +167
   instructions each (micro kernels), 9.7e9 to 10.5e9 on `walk` against
   6.98e9 in all; with the way out taken away (H) native `walk` executes
   0.844 of the interpreter's instructions.
2. **Held.** The excess is the way out and back, not the primitive: H
   removes about 180 instructions per primitive send; of its parts, the
   save is about 30 (H against Hn), `nativeContinue`'s checks about 21 (N),
   `regsAt` and `invoke` about 11 (B).
3. **Wrong in its mechanism.** P costs 40 instructions more than F for
   each of the 21 million sends it leaves to the VM, but the micro kernels
   read the two routes at the same cost (399 and 431 in P and in F); the
   0.84e9 is somewhere else in P's configuration, not located.
4. **Wrong as written.** The cost per primitive send is the same
   everywhere (+154 to +167), but it shows as an excess only on `walk`:
   `sends` (40 million primitive sends) reads 0.889 of I's instructions
   and `alloc` (42 million) 0.988. The kernel's tests read 1.057 in P and
   0.941 in F, 0.953 and 0.842 in time.
5. **Not decided.** No device ran a native `walk` with fewer
   instructions. On the Mac H's 0.844 of I's instructions gives 0.797 of
   I's time.
6. **Held on the iPhone, not on the iPad.** N's P-cluster clock over I's:
   `walk` 0.947, `fib` 0.964, `sends` 0.931 on the iPhone; 1.000, 0.980
   and 0.996 on the iPad. On the iPhone `walk`'s cycles read 1.035 of
   I's, so instructions cost cycles there too, not the clock alone.
7. **Not decided by the rule.** H and A gain on `walk` and cost no kernel,
   but need 4.9 and 3.8 percent of text against the rule's 2; B and N cost
   nothing and fit, and do not gain on `walk` alone.
8. **Not decided.** No slow-mode launch in the block; no way to ask for a
   waiting thread in the shell.

### Where the brief was wrong

- A native send to `at:` in the product configuration leaves through
  `k_send_rest` and VT_SEND_SLOW, not VT_INVOKE: the subset leaves
  `Object>>at:` to the VM on `walk`. The two routes cost the same.
- "Whose native run was only 15 percent faster than interpreted"
  (decision 79) is F's; P's is 4.7 percent, with more instructions than
  interpreted.
- Positions 3 and 4, as above.

### Recommendations for parts 2 and 3 (recommendations, not edits)

- Part 2 bounds first, under the rule, a form of H that adds no text at
  the send sites: the primitive number beside the cache line; the subset
  leaves every primitive method unbound so that a primitive send already
  reaches `k_send_rest` (and `k_send`) through the existing `act` check;
  there the line's primitive number sends it to a shared helper that saves,
  holds the method (decision 90), runs the primitive and continues through
  the resume entry, or redoes the send through `invoke` on a failure. Then
  N's sound form: `nativeContinue`'s "go on" decided before `nativeResume`
  where nothing can have unbound or stepped the frame. If H's text cannot
  come under 2 percent, its numbers go to the owner (rule T1).
- Inline `at:` (A) waits for H's numbers: added to H (HA over H) it takes
  `walk` to 0.951 and `sends` to 0.530 for 5.0 percent more text.
- Part 3 runs the devices by rule D1 to D5 in both orders, and keeps `fib`
  and `sends` as controls: they carry the iPhone's clock effect too.
- The return helper (question 4) is asked with H's numbers beside it.

### Deviations

- Six micro-kernel launches beside the first item 1 run; item 1 was run
  again whole and the first run kept apart.
- Item 2's count by stepping was replaced by reading and micro kernels
  (the debugger waited on a prompt).
- Item 4 has no arm with a waiting thread (the shell has no way to ask for
  one), as the brief allows.

### Not done, not verified

- No second run of any near kernel (no lever is built).
- The cheating builds' disassembly was not read.
- The iPad's slow mode was not seen, so D4 is untested on data.
- Nothing of item 3 ran on a device.

### Found, and not this module's

- The interpreter's own primitive send costs 237 to 295 instructions on
  the micro kernels, about twice a send between native methods; most of it
  is `primitiveSend`'s save and restore.
- N reads `st-closures` 0.728 of C: `nativeContinue`'s checks are a large
  part of the continuation after a special send there.

### Open questions (decisions only; build the recommended option)

1. May a primitive-send lever take more than 2 percent of the product
   module's text, if its form with no send-site code cannot? Recommended:
   bound the form with no send-site code first; put the numbers to the
   owner only if it fails.
2. Does part 2 build N's sound form together with H? Recommended: yes,
   as its second lever, read by the same rule.

## Parts 2 and 3 as revised after part 1

Written by the main session on 2026-12-09 from "Part 1 as measured" and
decision 91, while the owner was away. This replaces "Part 2 (proposed)"
and "Part 3 (proposed)" above. The rule is part 1's
(`~/kajo-scratch/iphone-walk/rule.txt`); it is not rewritten, and an
addendum gets its own time line.

### What part 1 leaves known (check before building on it)

- A native send to a primitive method costs 154 to 167 instructions more
  than the interpreter's. The parts, by reading: the primitive method's
  activation about 42, `nativeInvoke` about 75, `nativeContinue` about
  50.
- The cheating build of a shared helper took `walk` to 0.824 of the
  control in time and 0.844 of the interpreter's instructions, with a
  full save of the registers. With a partial save or none it answered
  wrong or crashed on the kernel's tests and on `alloc`: the save is not
  optional.
- That cheat put code at every send site: 4.9 percent of the product
  module's text, against the rule's 2. Its control arm, which only made
  the cache line 32 bytes, was 15 256 bytes smaller than the start.
- The cheat of `nativeContinue` answering "go on" before the stepping
  check and `nativeResume` read `st-closures` 0.728 and `closures` 0.911
  of the control and `walk` 0.968. It is unsound under unbinding and
  stepping as cheated.
- Neither lever moved the kernel's tests (0.996 and 0.998 in time).
- The cheats' patch is `patches/lever.diff` on babd9a3; it is a ceiling,
  not a design.

### Part 2: the levers, on the Mac

Step 0, from decision 90, before anything else and in commits of its own:
`doesNotUnderstand`'s handler is held across its two allocations, with a
forcing test that fails on the starting commit first (if no such test can
be made, the reading is written down and nothing is built, as for
decision 90's item 2); the test seam `VM.forwardMethods` gives the
promote-all hook the stop's roots and refuses a method whose frame is
live, as the redefine primitive does.

Step 1, the bound. A form of the helper with no code at the send sites:
a send that finds a method with no native code already leaves through
`k_send_rest` (and `k_send` in a cold function); there, when the method
is a primitive, a shared function saves the registers as a stop needs
them, holds the method in `Worker.primitiveMethod`, runs the primitive
and continues at the send's continuation, and on a failure, a
suspension, a refused store or an exhausted heap goes the way
`primitiveSend` goes today. Bound it first as a scratch patch by the
rule's M1 to S4 and T1. Two ways to know the primitive's number are
open, and the bound says which: beside the lookup cache's line, which
the interpreter's send reads too, or in what the send already reads of
the method's native entry. Prefer the one that leaves the interpreter's
send as it is.

Step 2. Build it only if the bound gains on `walk` (S3), costs no kernel
(S2) and fits T1. Tests before code. If it does not fit T1, it is not
built: its numbers go into the doc for the owner and part 2 goes on with
step 3.

Step 3. A sound form of the early answer: `nativeContinue` answers "go
on" without the stepping check and `nativeResume`'s walk only where
nothing can have stepped, unbound or retired the frame's code since the
way out. Say what makes that known (a word the stops that step, forward
or retire already store, or a count of stops), show it with the tests
that exist for stepping, forwards and retirement, and read it by the
same rule. If no sound form keeps the gain, say so and build nothing.

### Part 3: the devices

After the core tier passed on the final code commit: rule D1 to D5 on the
iPhone and the iPad, before (the starting commit's bundle) and after (the
final commit's), in both orders, `walk` with `fib` and `sends` as
controls. Then the repository's own shell is put back on both devices.

### Tests

- Step 0's forcing test, on the starting commit and on the head.
- The helper: the random programs reach it, shown by a counter of its
  own on the run line (`kajo run` and `kajo test`'s native line); each
  way out of it (failure with and without bytecodes, suspension, a
  refused store, an exhausted heap, a primitive that stops the world, a
  primitive that parks) has a test that reaches it, shown by a counter or
  a hook; decision 90's forcing test passes natively with the method
  bound late or not bound at all, which that module did not build; the
  retirement tests of decisions 88 and 89 pass with a worker inside the
  helper when its unit retires.
- Broken variants, each failing a named check or run by hand with its
  recorded line: the helper without its save (the kernel's tests failed
  under the cheat), without its hold, and the early answer taken where a
  step, a forward or a retirement came between.
- The kernel's and the tools' tests natively, and bound late.

### The bar

- By the rule: each lever built gains or costs nothing as the rule
  reads it, the kernel's tests are not slower, the product module's text
  is within 2 percent of 3 448 660 bytes, and the size ceiling in
  `scripts/native-check.sh` moves in the same commit with the reason if
  the text grows.
- `scripts/native-sends.txt` is unchanged: a primitive answered through
  the helper is still one native send (the brief's question 3).
- If the layout the lowering reads changes, the interface version and
  the layout hash change with it and an older module is refused at bind,
  with its test.
- `interpret` identical instruction for instruction, or every difference
  named with its reason and the aligned A/B read by decision 90's rule
  1b against this module's own control; `arith`, `ivars` and `st-ivars`
  at 1 worker are read and said whatever they read (decision 90).
- The core tier `failed=0` on the final code commit, or each failure
  counted on both commits under a clause written first. The late check
  (`native-late`) and the disassembly diff by hand after the last code
  commit.
- On the devices by D3: `walk` natively no slower than interpreted on the
  iPhone, or the number that is left with its cycles and its clock
  beside it. A device verdict that fails is said first; it is not a
  reason to build a lever the rule did not pass.

### Not in parts 2 and 3

Inline `at:` and `at:put:`. Any lever over 2 percent of text. The
product's configuration on the kernel's tests (decision 91's second
question). The return helper.

### Open questions (build the recommended option; decisions only)

1. Where the primitive's number lives. Recommended: where the
   interpreter's send is not changed, unless the bound shows the other
   form is the only one that gains.
2. Whether the helper handles every primitive or a list. Recommended:
   every primitive but the activation primitives, which already hand
   over; a list only if a way out cannot be made right in general.

## Part 2 as built

Built 2026-12-09 by a build agent from the main session's prompt
(`~/kajo-scratch/iphone-walk/prompt-parts-2-3.md`). Starting commit bcd0ac4.
Raw files are under `~/kajo-scratch/iphone-walk/` and are named relative to
it. Toolchain: swiftly's swift.org 6.4.2 first on PATH (`part2/env.txt`).
The rule is part 1's `rule.txt`, unchanged; no addendum was written.

### Not met, or weaker than asked, said first

- **The helper takes `walk` to 0.950 of the start in time and 0.898 in
  instructions, which is still 1.13 of the interpreter's instructions**
  (`part2/step2/real/table.md`: the head 30.36e9, the interpreter 26.84e9).
  Part 1's iPhone rows read time against instructions closely on this
  kernel, so `walk` is not expected to reach the interpreter there; part 3
  says what it reads. A lean form that reaches 0.763 of the control in
  instructions (0.974 of the interpreter's) was bounded and not built: it
  is a second copy of `primitiveSend`'s rules (below, "Not built").
- **On the iPhone `walk` is still 1.5 to 2.7 percent slower than
  interpreted, inside the rule's spread.** By D3 it is "no slower" in both
  after-blocks of the cooled pass (1.015 and 1.027 of the interpreter in
  median time against bounds of 1.045 and 1.080), with 0.982 and 0.984 of
  its cycles at 0.96 of its clock; the before-blocks read 1.087 and 1.094,
  "slower". The phone did not stay at "nominal" through any block: each
  started there and warmed to "fair" or "serious" within it (Part 3).
- **Step 3 is not built.** The sound early answer in `nativeContinue` does
  not gain on `walk` by the rule (0.983 of its control in time, 0.968 in
  instructions; S3 asks for both under 1 - s and 0.98), so by P1 it is not
  built. Its other rows are large and are put to the owner; they are read
  against a control that carried a cost of its own (next item).
- **The bound's control was not the start.** Step 1's prototype put the
  early answer's token refresh (a store in `nativeContinue`) into every arm,
  the control included, and that store cost `st-closures` a third of its
  cycles; so the bound's `st-closures` rows (H 0.954, E 0.706 of the
  control) are against an inflated control, while `walk` was not affected
  (the real build's 0.950 equals the bound's). The real build's first run
  under the rule found the store (`st-closures` 1.325, COSTS) and it was
  removed (36da6c1); the second run is the one this section reads.
- **Two ways out are shown with a hook, not inside a primitive**: a
  primitive that parks (the worker held inside the helper at the wrapper
  hook while host stops run, as decision 90 did) and a stop inside the
  helper that retires the caller's unit. "A primitive that stops the world"
  is reached for real (`gc:`, primitive 11).
- **The broken variants are by hand**: each traps or answers wrong, which
  cannot live in the suite (below, with their lines).

### Step 0: decision 90's two small fixes

**`doesNotUnderstand` holds its handler** (dd2f029 the forcing test and its
hook, 430d8c8 the fix). The hook kind `dnuHandlerHookKind` (4) in
`doesNotUnderstand`, after the handler's lookup and before the Message's
two allocations, parks worker 1 for host stops; the test
(`Tests/KajoVMTests/Interpreter/DNUHandlerTests.swift`) replaces the handler
in its class and collects. On dd2f029's product, 3 of 3
(`part2/step0/dnu-start-interpreter-{1,2,3}.txt`): `dnu-handler:
engine=interpreter fired=true freed=true landed=false tries=300 parks=303
answer=@1` with the nursery verifier's `root @412 names a freed entry`; the
native run (module bound at start, its methods roots) `freed=false answer=7`
3 of 3. The fix stores the handler in `Worker.primitiveMethod` (a root of
every stop, rewritten by a forwarding stop; no primitive runs there, so
the word is free) before the allocations and reads it back after. On the
head both engines read `freed=false answer=7`, 3 of 3
(`part2/step0/dnu-head-*.txt`). The broken variant `primitiveMethodNotARoot`
by hand (`KAJO_DNU_HANDLER_BROKEN=1`, `part2/step0/dnu-broken-variant.txt`):
`freed=true answer=@1`. No worker offset moved.

**The seam `VM.forwardMethods`** (4e14405 the forcing tests, e2d79cc the
fix). It gave `becomeForward` an empty array of extra roots, so the
promote-all scavenge it begins with ran from no roots, and it forwarded a
method a frame runs. `Tests/KajoVMTests/Native/ForwardSeamTests.swift`: a
young Array held only by a Process's stack while the seam forwards two
methods the Process does not run, and the method it runs. On 4e14405's
product each test trapped in the load of a freed entry
(`ObjectMemory.swift:206`), alone and together, 3 of 3
(`part2/step0/forward-start-*.txt`). The fix passes `stop.roots()` and
refuses with the redefine primitive's own check (`runningMethod`, through
`processRunning` in `ObjectModel/LiveClasses.swift`); `VM.lastForwardRefusal`
says why. On the head, 3 of 3 (`part2/step0/forward-head-*.txt`):
`which=0 forwarded=true answer=42` and `which=1 forwarded=false
refusal=the Process 1 runs UndefinedObject>>holder: try again when it has
left answer=42`, no verifier failure. The retirement and late-binding
suites pass with the refusal (`part2/step0/neighbours-1.txt`).

### Step 1: the bound

A scratch patch in `part2/builds/bound` (a clone of e2d79cc; removed before
the hand-back), never committed: a primitive method's activation tail-calls
a shared `k_prim` (`KAJO_PROTO_LOWER=1`), which calls a new VT slot that runs
`primitiveSend` and answers "go on" on a plain success with no stop since
the frame was checked; `k_send_rest` takes "go on" from VT_SEND_SLOW. Arms
(`KAJO_PROTO_VM`): C and C2 the build with both off, H the helper calling
`primitiveSend`, Hl the helper's lean copy (`primitiveSend`'s success path
with no `restore`, its other paths a copy), E `nativeContinue`'s early answer
alone, HE both. Rotated five runs, 1 worker, 18:53:31 to 19:15:04
(`part2/step1/raw-final.txt`, the tests row run again into `raw-tests.txt`
because the first run's relative path lost it; `table.md`). M3: every arm's
checksums and send counts are the interpreter's on every kernel. S1: s =
0.0308, s_c = 0.0205.

| arm | walk ms/C | walk instr/C | walk cycles/C | costs | near | tests ms/C | geomean (without the largest) | kernel image text |
|---|--:|--:|--:|---|---|--:|--:|--:|
| H | 0.950 | 0.899 | 0.949 | none | none | 1.000 | 0.974 (0.970) | 3 435 092 (-0.4 %) |
| Hl | 0.885 | 0.763 | 0.884 | none | none | 0.995 | 0.936 (0.928) | 3 435 092 (-0.4 %) |
| E | 0.983 | 0.968 | 0.985 | none | none | 0.999 | 0.962 (0.957) | 3 448 660 (0) |
| HE | 0.950 | 0.899 | 0.950 | none | none | 0.997 | 0.945 (0.938) | 3 435 092 (-0.4 %) |

By P1 H, Hl and HE pass and E does not gain on `walk`. The other kernels
(ms/C): H `sends` 0.909, `alloc` 0.951, `closures` 0.903; Hl `sends` 0.773,
`alloc` 0.846, `closures` 0.784; E `sends` 0.946, `closures` 0.931,
`st-closures` 0.706 (against the inflated control, above). The text falls:
the activation of a primitive method is now one tail call. Where the
primitive's number lives: in the activation's own constant (the method's
native entry, which the send already reads), and for a primitive method
with no native code the VM reads it from the method in VT_SEND_SLOW as
`invoke` does. The lookup cache's line is unchanged, so the interpreter's
send is unchanged (open question 1 as recommended).

### Step 2: the helper, built (9a1cf3d, 36da6c1)

H, the simplest form that passes (it calls the code that already keeps
`primitiveSend`'s rules). Hl passes too and gains more, but it is a second
copy of those rules or a change to `primitiveSend`, which the prompt keeps
to "last resort" and to "only if no other form gains"; it is not built and
is put to the owner.

- `lower/src/lib.rs`: a primitive method's activation (`kn_A`) puts its
  primitive's number in bits 54 to 63 of the continuation word and its argc
  in bits 56 to 63 of the method word and tail-calls `k_prim` (shared per
  unit); `k_prim` calls VT_PRIM (slot 14) and, on "go on", the caller's
  resume point through the resume table as `kn_A` did. The activation
  primitives (80 to 89, `ACT_PRIM_FIRST`, `ACT_PRIM_LAST` in the facts) keep
  VT_INVOKE. `k_send_rest` takes the answer 1 from VT_SEND_SLOW at the
  send's resume point. A resume index past 2^22 is refused by an assertion.
- `Sources/KajoVM/Native/NativeInterface.swift`: `nativePrimitive` (VT_PRIM)
  and `nativePrimitiveSend`: `primitiveSend`, the wrapper hook (kind
  `.invoke`, so the tests that hold a worker in VT_INVOKE hold it here), then
  "go on" only when the Process runs, the answer is in the same frame at the
  send's pc, and `Worker.goOn.stops == Worker.goOn.checked`; anything else
  is `nativeContinue`'s. `nativeSendSlow` sends a primitive method with no
  native code (not an activation primitive) the same way.
- The token (`NativeGoOn`, last in `Worker`, so no offset moves): `stops` is
  bumped by `noteEpoch` (every stop the worker lives through), by primitive
  158 when it sets a step mode, and by the standalone interpreter's pauses;
  `checked` is taken at the driver's native entry only. What makes the
  early answer sound: unbinding and retirement happen only in stops and a
  step begins only through primitive 158, so with `stops` unchanged since
  the entry the caller's frame is bound with the code that runs it (the
  argument is in the struct's comment). The test that fails without it:
  `aCallerRetiredWhileAWorkerIsInsideTheHelperIsNotResumedNatively` holds
  a worker inside the helper while the caller's unit retires; with
  `goOnIgnoresStops` the helper resumes through the retired range's trap.
- Interface version 3 (`nativeFormatVersion`), facts version 2
  (`FACTS_VERSION`, `AOTLowering.factsVersion`); the layout hash changes with
  `FORMAT_VERSION` and the two new constants. `aModuleOfInterfaceVersion2IsRefused`:
  `refused=interface version 2, this VM's is 3 bound=0`.
- Counters on the run line and `kajo test`'s native line: `nativePrimCalls`,
  `nativePrimGoOn`, `nativeSendSlowPrims`, `nativeSendSlowGoOn`,
  `nativePrimAfterStop`, `nativePrimOther`. On `walk` (every H launch,
  `part2/step2/real/raw.txt`): `nativePrimCalls=41947144
  nativePrimGoOn=41947144 nativeSendSlowPrims=20971524
  nativeSendSlowGoOn=20971524 nativePrimAfterStop=0 nativePrimOther=0`.
- `scripts/native-sends.txt` is unchanged: the send is counted where it was.

**The ways out, each reached** (`Tests/KajoVMTests/Native/PrimitiveHelperTests.swift`,
natively against the interpreter, `part2/step2/` runs):

| way | native line | counter |
|---|---|---|
| plain success | `way=succeed answer=9 primCalls=3 primGoOn=3` | `primGoOn` |
| failure with bytecodes | `way=failWithCode answer=7 primOther=1` | `primOther` |
| failure without bytecodes | `way=failWithout error=primitiveFailed primOther=1` | `primOther` |
| a refused store | `way=refuse answer=-5 primGoOn=2 primOther=1` | `primOther` |
| a primitive that stops the world | `way=stop answer=9 primAfterStop=1 primGoOn=3` | `primAfterStop` |
| a suspension | `way=waiter answer=5 primOther=1` | `primOther` |
| an exhausted heap | `exhaust: failure=error: outOfMemory #new: ... nativePrimOther=1` | `primOther` |
| a stop inside the helper retiring the caller | `callerRetired answer=5000 primAfterStop=1 toInterpreterUnbound=1` | `primAfterStop` |
| a worker parked inside the helper while its own unit retires | `aRangeIsNotGivenOutWhileAWorkerIsInsideItsUnitsWrapper(.invoke)`, now through `k_prim` (asserts `primCalls > 0`) | hook |

Decision 90's forcing test now also runs with the method bound late and
with no native code (`PrimitiveMethodTests`): `engine=native-late ...
freed=false invokeAfter=true answer=7` and `engine=native-none ...
freed=false invokeAfter=true answer=7`. The random programs assert that
they reach the helper in each native configuration (`random-helper` line,
`HelperTally`, kept apart per suite).

**Broken variants, by hand** (`part2/step2/broken-*.txt`):
`goOnIgnoresStops` (`KAJO_GO_ON_BROKEN=1`): `KajoVM/NativeRetirement.swift:55:
Fatal error: native: a worker entered the code of a retired unit through
its resume range`. `primitiveHelperNoSave` (`KAJO_PRIMITIVE_HELPER_NO_SAVE=1`):
`answer=@1` where 42 is right, with every allocation collecting. The hold
(`KAJO_PRIMITIVE_METHOD_BROKEN=1`, the method bound late through the
helper): `freed=true` then `ObjectMemory.swift:206: Assertion failed`.

**The rule on the real build** (`part2/step2/real/table.md`, 19:57:22 to
20:06:26; C and C2 the start e2d79cc's release `kajo` and modules, H the
head's, I the head interpreted; beside it `lghub_updater` at 19 percent):
s = 0.0298, s_c = 0.010; M3 every arm, every kernel. H: `walk` 0.950 in
time, 0.898 in instructions, 0.951 in cycles, GAINS; no kernel COSTS or
near; `sends` 0.906, `alloc` 0.955, `closures` 0.887, `st-closures` 1.010,
`arith` 1.024 at instructions 1.000 and cycles 1.000; the kernel's tests
0.999; geomean 0.973 (0.969 without the largest); the kernel image's
module 3 435 092 bytes, 13 568 under the start (the ceiling in
`scripts/native-check.sh` does not move). The first run of the real build
(`real/table-1.md`) read `st-closures` 1.325 COSTS; see "Not met".

### The hot path and the checks by hand

All on 460c397, whose code is the final code commit 36da6c1's (only the doc
differs), after that commit (`part2/gates/`):

- The disassembly diff of bcd0ac4 against the head (`gates/disasm-1/list.txt`,
  `reasons.txt`): `functions compared=403 same=364 differ=39 unpaired=8`;
  `interpret`, `primitiveSend`, `nativeInvoke` and `nativeContinue` the same
  instruction for instruction. The 39: `doesNotUnderstand` (step 0),
  `enterVM`, `parkLocked`, `stopWorld` and 32 of its specializations
  (`noteEpoch` inlined bumps the token), `verifySchedule` (lines moved
  above it), `nativeSendSlow`, `drive`, `Interpreter.init(image:)` (the new
  words zeroed), the outlined destroy of `NativeBinding`. Unpaired: the new
  functions and `makeNativeInterface`'s new argument.
- `just arc-check`: `names: 162 of 162 found (157 symbols of 147 functions,
  15 of 15 atomics probes)`.
- The aligned A/B, read by decision 90's rule 1b (the interpreter's
  `doesNotUnderstand` changed): the start against itself
  (`part2/ab-control/table.md`), then the head against bcd0ac4
  (`part2/ab-head/table.md`, `read-1b.txt`). No row costs (instructions at
  most 1.002). Near, on the median alone: `alloc` 1 worker 1.006 (fastest
  1.000), `st-sends` 1 1.007 (1.001), `storeheavy` 1 1.003 (1.001), `fib` 8
  1.064 (1.006), `st-ivars` 8 1.062 (0.983). `arith`, `ivars` and `st-ivars`
  at 1 worker read 0.985, 0.992 and 0.987 (decision 90's near rows, now on
  the fast side, instructions 1.000). `alloc` at 8 workers 1.003.
- `native-golden`, `native-kernel-test`, `native-cc` rc 0 (the fixture
  unchanged, every store with a row), `native-late` rc 0 (332 tests bound
  late), `just seeded` rc 0 (17 tests, no scheduler symbol in the default
  `kajo`), `just model-check`, `just ios-check`, `just apps` rc 0
  (`gates/byhand-1/summary.txt`, 20:16 to 20:32).
- The model (`docs/models/native-tier.md`) is unchanged: the early answer
  leans on its claim that unbinding (a forward, a death) and retirement
  happen only in a stop; no step of the model changed.
- The Linux pieces `build golden kernel-test stop vm-tests` rc 0
  (`gates/linux.txt`: 583 tests, `findings_skipped=1`, `tsan_reports=0`,
  `kajovm_warnings=38` as decision 90's by-hand run).
- The whole suite in shards, plain (`gates/plain-suite.txt`): rc 0 in 496 s,
  the VM shard 577 tests (563 before: 14 new cases).
- The new and changed suites under ThreadSanitizer beside twelve busy loops
  (`gates/tsan-new/summary.txt`): `rc=0 loops_alive=12/12 reports=0`, the
  native random programs (23 configurations) among them.

### The tier

`KAJO_CHECK_OUT=~/kajo-scratch/iphone-walk/part2/check just check` on
edb56fd, whose code is the final code commit 36da6c1's
(`part2/check/gates.log`): `check-tier done core failed=0 8934s` (decision
90's tier 8958 s), 21 gates rc 0, `leftover=0`. Against that tier:
`swift-test-load` 569 s (538), `tsan-load` 2847 s (2959), `test-release`
207 s (222), `soak` 326 s (272), `linux` 988 s of 3600 (967), `native-golden`
178 s (180); the rest within a few seconds. Test counts: the VM shard 577
(563: the 14 new cases cost `swift-test-load` about 30 s), the compiler shard
183, tools 39; 0 sanitizer reports in `tsan-load`; the four fuzzers
`build=ok` (runs: kasm 2 065 598, snapshot 3 209 415, syntax 791 940,
protocol 1 851 856). The margins table (`check/margins.md`) has no THIN or
PAST row. The tier's A/B (`check/ab/table.md`) by rule 1b: no row costs
(instructions at most 1.002); `arith`, `ivars` and `st-ivars` at 1 worker
0.988, 0.990 and 0.989; `alloc` at 8 workers 0.997. The matrices
(`check/matrix-mac.txt`, `check/matrix-iphone.txt`): 0 fallbacks; the oracle
ring rows (`young=stw`) missed 7, 6 and 7 frames of 1200 on the Mac and 4,
1 and 6 on the iPhone (decision 90's: 5, 4, 6 and 3, 4, 1); the hog rows
miss by design.

### Step 3: not built

See "Not met". E's walk row fails S3. A sound form exists and was bounded:
the same token, checked first in `nativeContinue` for every wrapper. It
would be a second reader of the token in `nativeContinue`, which is the
path whose one extra access cost `st-closures` a quarter of its cycles on
the real build; it would need its own real-build reading.

## Part 3 as measured

Measured 2026-12-09 and 10 by the same agent after the tier passed, by rule
D1 to D5. Each block: the bundle built and installed with `KAJO_SHELL_AOT=1`
through the tree's own `scripts/device.sh build` (before: bcd0ac4's tree;
after: 460c397's, whose code is the final code commit's), then part 1's
`scripts/rows.sh` (I against `native=1`, `walk`, `fib`, `sends`, ten
launches an arm, rotated). Order before, after, after, before. Raw rows,
builds and the block log under `part3/<device>/`; D2 and D3 by
`part3/scripts/d3.py` (`part3/d3-*.txt`), tables by part 1's `table4.py`
(`rows-*-table.md`).

**The iPhone 13 Pro, the cooled pass** (`part3/iphone-cool/`, 00:06 to
00:25; `blocks2.sh` probes `fib` once a minute until a launch starts at
"nominal", then runs the block):

| block | walk N/I ms | s_d (fib I) | D3 | instructions | cycles | clock | thermal at launch start |
|---|--:|--:|---|--:|--:|--:|---|
| 1 before | 1.087 | 0.046 | slower | 1.259 | 1.038 | 0.952 | nominal 26, fair 34 |
| 2 after | 1.015 | 0.045 | no slower | 1.130 | 0.982 | 0.963 | nominal 14, fair 26, serious 20 |
| 3 after | 1.027 | 0.080 | no slower | 1.130 | 0.984 | 0.960 | nominal 13, fair 21, serious 26 |
| 4 before | 1.094 | 0.042 | slower | 1.259 | 1.038 | 0.951 | nominal 12, fair 19, serious 29 |

`walk` medians: before I 3756 and 3815 ms, N 4082 and 4175; after I 3830
and 3797, N 3886 and 3900. The clock's part: native code runs the P cluster
at 0.95 to 0.96 of the interpreter's clock in every block, before and after;
after the helper the cycles are under the interpreter's (0.982, 0.984), so
what is left of `walk`'s time is the clock, not the instructions. `fib`
N/I 0.30 to 0.31 and `sends` 0.45 to 0.46 after (0.51 before); `sends`
gains with the helper too (its instructions 0.808 of I against 0.893).

**The iPhone, the first pass** (`part3/iphone/`, 23:29 to 23:46, no wait for
"nominal"; the phone had just run the tier's matrix): blocks 1 to 4 read
1.090, 1.021, 1.007 and 1.062 (s_d 0.058, 0.056, 0.034, 0.133); block 4's
interpreted `walk` spread from 4003 to 6876 ms. Kept as a row; the cooled
pass decides.

**The iPad Pro** (`part3/ipad/`, 23:47 to 00:06, every launch at "nominal"):

| block | walk N/I ms | over fast mode | s_d | instructions | cycles | clock | slow-mode launches (I, N) |
|---|--:|--:|--:|--:|--:|--:|---|
| 1 before | 0.951 | 0.951 | 0.010 | 1.260 | 0.951 | 1.000 | 0, 1 |
| 2 after | 0.892 | 0.891 | 0.010 | 1.130 | 0.891 | 0.996 | 0, 1 |
| 3 after | 0.893 | 0.893 | 0.010 | 1.130 | 0.893 | 0.996 | 0, 1 |
| 4 before | 0.954 | 0.953 | 0.010 | 1.260 | 0.952 | 1.000 | 0, 1 |

D4: one N launch of `walk` a block in the slow mode (above 1.08 of the
arm's fastest), none of I; the verdict over all ten and over the fast mode
alone is the same. Before the helper the iPad was already faster natively;
it gains 6 percent more.

**The devices afterwards** (`part3/restore.txt`): the repository's own
shell built and installed on both, `device.sh: built KajoShell Release in
13s, installed dev.katajamaki.kajo.shell`, each device.

### Deviations

- Step 1's bound used one prototype build for every arm (as rule M1 asks:
  the control is the same build with the lever off), and the prototype put
  the token's refresh in the control too; the real build was then read
  against the start, where the refresh's cost showed and was removed.
- The bound's tests row was run again into its own file (`raw-tests.txt`):
  the first run's relative output path lost it.
- Part 3 has a second iPhone pass that waits for "nominal" before each
  block (`blocks2.sh`), after the first pass ran hot.
- No addendum to the rule was written; the real-build reading uses the
  start's build as C and C2, the rule's own arms in every other respect.

### Not done, not verified

- Hl (the lean copy) and step 3 (the early answer in `nativeContinue`) are
  not built; their real-build costs are not measured.
- Stepping's case of the token (primitive 158) has no test of its own; the
  kernel's and the tools' tests, which step, run natively and bound late
  (`native-kernel-test`, `native-late`) and pass.
- Why one load and compare of the token in `nativeContinue` cost
  `st-closures` a quarter of its cycles at equal instructions is not
  established (the disassembly of that build was not read).
- No device row ran a whole block at "nominal" on the iPhone.

### Found, and not this module's

- `st-closures` on the Mac is sensitive to `nativeContinue`'s code shape:
  one extra load and compare there took a quarter more cycles.
- The iPhone warms from "nominal" to "serious" within one block of 60
  launches (about three minutes); its clock falls from 3.2 to 2.8 GHz.

### Open questions (decisions only; recommendations)

1. Build the lean helper (Hl: `primitiveSend`'s success path without its
   `restore`, its other paths shared through a split of `primitiveSend`
   into the call and the after-part), which takes `walk` to 0.885 of the
   start and 0.97 of the interpreter's instructions? It changes the
   interpreter's `primitiveSend`. Recommended: yes, as a module of its own,
   with the A/B by rule 1b, because the iPhone's remaining gap is the clock
   and fewer instructions are the lever left in reach.
2. Build step 3's early answer in `nativeContinue` (E: `st-closures` 0.706
   and `closures` 0.931 of an inflated control, `walk` 0.983)? Recommended:
   bound it again against the true start first; `nativeContinue` proved
   sensitive to one load.
3. The return helper (decision 83's question 1): with the helper built the
   module is 0.4 percent smaller than the start, so a return helper's text
   saving (1.51 to 1.32 of the C product's text in decision 83) and its
   `fib` cost (5 to 7 percent) are as decision 83 measured them.
   Recommended: not now; the iPhone's `walk` is within the rule's spread.
