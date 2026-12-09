# The iPhone's speed on `walk`: what a native send to a primitive costs

## Status

Brief, 2026-12-09, by the main session while the owner was away ("Keep
working on this, independently"). The owner, 2026-12-08, on decision 82's
first question: "we can work on the iPhone speed when the other work is
done". The other work is done (decisions 83 to 90), so this is the next
planned module in the owner's order, which `docs/PROCESS.md` lets start
without asking. Part 1 measures and builds nothing; parts 2 and 3 are
written here as proposed and are revised from what part 1 prints before
any agent starts them. The owner may reverse the choice to start, and
each choice below.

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
