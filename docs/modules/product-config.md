# The product's configuration on real Smalltalk code: measure, then fix

## Status

Brief, 2026-12-10, by the main session while the owner was away. The
owner, 2026-12-09, on decision 91's second question (a measurement of
where the product's configuration spends the kernel's tests): "yeah,
measure and fix". So this is the next planned module, ahead of compiling
in the process. Part 1 is measured (2026-12-10, decision 93, "Part 1 as
measured" below). Parts 2 and 3 are revised from it at the end of this
file ("Parts 2 and 3 as revised after part 1"). Part 2 is built
(2026-12-10, decision 94, "Part 2 as built" below): the default subset
also follows special sends of `=`, `size` and `at:`. Part 3 (the
devices) is measured (2026-12-10, decision 95, "Part 3 as measured"
below): the default stands on the iPhone and the iPad. The module is
done. The owner may reverse each choice below.

## What it is

A Release app ships native code for a subset of its methods: the methods
with a loop and every method whose selector such a method sends
(`AOTSubset(callees: true)`, the default of `kajo aot`). Everything else
runs interpreted. On the twelve kernels that subset costs 0.3 percent
against compiling everything (decision 37). On real Smalltalk code it
costs most of the gain: the kernel's tests run 10 percent faster than
interpreted in the product's configuration and 35 percent faster with
every method compiled.

The module finds where the product's configuration loses that time and
fixes what the measurement names. It does not start from a fix.

## What is known (check these before building on them)

The main session's look on 0f10eb2, the Mac mini, a release `kajo`, three
runs an arm (`~/kajo-scratch/product-config/look/`). I is interpreted, P
the product's configuration, F every method (`--full`).

- **The kernel's test run is half waiting.** Three tests sleep 2 s each
  by design (`SourceRecordTest>>testAReaderDuringARedefinitionFindsTheSource`,
  `KnownFaultsTest>>testAPragmaReaderAtTheInstallFindsTheMethod`,
  `DevelopmentTest>>testTerminateEndsAProcessWhoseUnwindBlockHangs`), the
  same in every arm. The run takes 11.4 s of which 5.2 s is CPU.
- **Without those three tests** the tests' own times sum to 5.27 s (I),
  4.74 s (P) and 3.41 s (F): P 0.90 of interpreted, F 0.65. The process's
  user CPU agrees (5.24, 4.71, 3.41 s). Decision 91's "4.7 percent
  faster" and "15.8 percent" were over the whole run, sleeps included.
- **Instructions** (the process, `/usr/bin/time -l`): I 63.77e9, P
  66.98e9 (1.050), F 59.16e9 (0.927).
- **P crosses between the engines 16.7 million times a run.** Native
  entries 16 748 542, left for an unbound method 16 745 976, entered
  again at a return 16 693 319. F: 4045 entries, 798 leaves.
- **Slow calls are common in both.** P: 42.99 million native sends and
  38.65 million calls of `nativeContinue`. F: 88.46 million and 63.04
  million, with 23.60 million resumes. Which wrappers make them is not
  measured.
- **F loses a quarter of the primitive helper's early answers after a
  stop:** 5 334 320 of 21 668 975 helper calls took `nativeContinue`
  because a stop came since the worker's last native entry, and F enters
  4045 times a run. P loses 13 882 of 9 403 939.
- **Sizes.** P compiles 1165 of 3554 methods, 3 435 092 bytes of text. F
  compiles all, 12 010 720 bytes.
- **What the work is.** 3.5 s of the interpreted 5.27 s is the Smalltalk
  compiler compiling every method (`LiveCompileTest`, `CompilerTest`,
  `TypeSyntaxTest`). Its recursive methods have no loop.
- The subset picks callees by selector: every implementor of a selector
  that a looping method or its blocks send
  (`Sources/KajoAOT/Options.swift`, `AOTSubset.select`). `--subset
  loops|callees[,no-accessors][,max=<bytes>]` are its forms.

## Starting positions (to be measured in part 1; say where one was wrong)

1. The crossings are the product configuration's loss: 16.7 million
   round trips, each some hundreds of instructions.
2. A wider subset (callees of callees, or the closure under "sends")
   removes most crossings for a text between P's and F's. Where the knee
   is, nobody knows.
3. A cheaper crossing is possible without a wider subset (what
   `nativeSendSlow`, `nativeContinue`, `markCaller`, the driver's exit
   and its entry cost per round trip).
4. Most slow calls in F are block `value`s through VT_INVOKE and special
   sends that miss their inline path.
5. The lean primitive helper (decision 92's Hl) and the early answer in
   `nativeContinue` (E) are small on real code.
6. A refresh of the early answer's token after a stop matters to F and
   to a tier that compiles in the process, and not to P.
7. The tools' tests on the development image behave as the kernel's do.

## Parts

### Part 1: measure, build nothing of the product

Scratch patches and counting builds are never committed.

1. **The measure.** Rows: the kernel's tests without the three sleeping
   tests (the tests' own times summed from the event stream, and the
   process's CPU and instructions for a run that leaves them out through
   `--test` or `--filter`), the tools' tests on the development image the
   same way, and the twelve kernels as the cost check. The start against
   itself first, for the spread of each row.
2. **Where P's time goes.** A counting build: calls of each wrapper slot
   with their outcome; crossings by callee method and by caller, with the
   cumulative share of the top methods; native entries by reason. A micro
   kernel that does only a crossing (a native loop sending to one small
   unbound method), beside the same send native to native and interpreted
   to interpreted, for the instructions and cycles of one round trip.
3. **Where F's time goes**, by the same counts: F is the ceiling of any
   subset and is itself only 35 percent faster than interpreted, where
   the kernels are 3 to 10 times faster.
4. **The rule**, written and dated before the first lever number. It says
   what gains, what costs, what is near, the spread each clause carries,
   the text a lever may add, and how a lever chosen from a profile of one
   row is judged on the other row.
5. **The bounds**, each lever under the rule with a scratch build:
   subset rules wider than today's (callees to depth 2 and 3, the
   closure, a byte budget), each with its text; a cheaper crossing; Hl;
   E; the token's refresh after a stop; and whatever items 2 and 3 name
   first. Starting positions 1 to 7 are each said to hold or not.

### Part 2: build what the rule passes (proposed)

- Step 0, the core's two owed items, each with its forcing test first:
  `markedSend` (`ObjectModel/Frames.swift`) holds its
  `doesNotUnderstand:` handler across the Message's allocations as
  `doesNotUnderstand` does since decision 92; and a test that steps a
  Process through primitive 158 from native code against the helper's
  token, with `goOnIgnoresStops` as its broken variant.
- A lever that passes and adds at most 2 percent to the product module's
  text (3 435 092 bytes on the kernel image) is built as the default.
- A subset rule that passes on speed and adds more is built as an option
  of `kajo aot` that no default chooses, with its tests; whether it
  becomes the default is the owner's question, asked with the table of
  text against time.
- A lever that changes which methods the default compiles changes
  `scripts/native-sends.txt`; the fixture is then regenerated in the
  same commit with the checksums shown equal and the reason said.

### Part 3: the devices (proposed)

The kernel's tests through the shell on the iPhone and the iPad,
interpreted against `native=1` in one bundle, before and after in both
orders, by the `walk` module's D-rules with the thermal state, the
cycles and the clock of each launch.

## Tests

- Part 1 commits no test. Its evidence is raw files and tables.
- Part 2: step 0's two forcing tests, failing on the start; for each
  built lever a test that reaches it by a counter, and its broken
  variant; a new `kajo aot` option has a refusal test for a bad value.

## The bar

- Part 1: every number in the doc has its raw file; the rule's file time
  is before the first lever's; the levers' checksums and test results
  equal the start's.
- Parts 2 and 3: the core tier `failed=0` on the final code commit;
  `interpret` identical instruction for instruction, or the A/B read by
  decision 90's rule 1b; the size ceiling moved only with the reason
  said; the late check and the disassembly diff by hand after the last
  code commit; the device verdict by the rule.

## Rules of the house that bind here

- A lever's ceiling is read on real code beside the kernel it is for.
- A bound's control arm is the starting commit's build.
- A kernel run headless has no stop; a path guarded by "no stop since"
  is also run with `--young stw`.
- A workload's time is read with its fixed waits taken out.
- A subset chosen from one workload's profile is judged on another.
- Results and builds live apart; a removal names a literal path.

## Not in this module

- Compiling in the process, and anything that binds while workers run.
- Inline `at:` and `at:put:` at send sites.
- The return helper (decision 83), which is the owner's.

## Deliverables

Part 1: "Part 1 as measured" in this file, the rule, the tables, the
scratch patches and scripts under `~/kajo-scratch/product-config/`, and a
hand-back that says first what was not met.

## Open questions

Built as recommended; the owner may reverse each.

1. Is 2 percent of text the most a lever may add and still become the
   default without asking? Recommended yes.
2. May a wider subset ship as an option that no default chooses until
   the owner decides? Recommended yes.
3. Are the kernel's tests, which are mostly the Smalltalk compiler at
   work, the right stand-in for real code, with the tools' tests as the
   second row? Recommended yes; an app's own code would be better and
   none exists yet.

## Part 1 as measured

Built 2026-12-10 by a build agent from
`~/kajo-scratch/product-config/prompt-part-1.md`, start a4c8d79, the Mac
mini, swift.org 6.4.2 first on PATH, release builds, 1 worker. Nothing of
the product changed. Raw files are under `~/kajo-scratch/product-config/`
and are named relative to it. Scratch patches (never committed) are in
`patches/` with the commit they apply to (`COMMIT`, `count.commit`).

### Not met, said first

- **No lever passes the rule within 2 percent of text except two lists of
  methods taken from a profile** (PK, +1.0 percent, and PD, +1.2 percent).
  Every rule-based wider subset that gains is over 2 percent of text: the
  special-send callees (Spe) at +2.3, the closure at +59.0.
- **A cheaper crossing was not bounded by a cheating build.** Its ceiling is
  arithmetic over the micro kernels and the counts (item 2): about 9.4e9
  instructions and 1.5e9 cycles of the kernel's tests, the same order as
  binding the callees, which the subset levers measured.
- **The parts of one round trip are not counted instruction by
  instruction.** The micro kernels give the whole (690 instructions, 111
  cycles); the disassembly gives only the static size of each function on
  the path (`part1/item2/disasm/`), not the path through it.
- **Hl as built here is not decision 92's Hl.** Its first form (no check of
  the saved registers) trapped in the kernel's tests (rc 133 and 138, every
  launch, `part1/item5/raw-A.txt`); the second form checks sp, fp and hdr
  and is less lean (walk 0.987 of C, not 0.885). Which primitive moved the
  registers was not found.
- **The machine was not quiet.** `corespotlightd`, XProtect and mdworker
  took one to two cores at times (the `beside` lines of each raw file);
  every run interleaved its arms, and each clause carries its run's own
  spread.
- **The development image's own tests are a small row**: 0.43 s of test
  time against 0.04 to 0.07 s of load. Its spread floor is 0.020 by the
  rule.
- No device was driven (part 3 is not part 1's). No prompt was met.

### Item 1: the measure, the start against itself

Five rotated runs, arms I (interpreted), C and C2 (the start's product
configuration, twice), F (`--full`), 00:56:53 to 01:04:05
(`part1/item1/raw.txt`, `table.md`; `scripts/measure.sh`, `table1.py`).
Rows: the twelve kernels; the kernel's tests without the three that sleep
(268 tests by name, `modules/img/kernel268.tests` copied to
`part1/item1/kernel268.tests`); the development image's own 95 tests
(`tools/` and `types/`, `part1/item1/nonkernel.tests`); and the same two
processes with no test selected (load, bind, exit), whose medians are taken
off the test rows' process CPU, instructions and cycles. Test time is the
tests' own `us` summed from the event stream.

| row | P/I time | P/I instr | P/I cycles | F/I time | F/I instr | F/I cycles | C2/C time | C2/C cycles |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| kernel's tests (268) | 0.899 | 1.050 | 0.896 | 0.648 | 0.925 | 0.640 | 0.998 | 0.998 |
| development image's tests (95) | 0.966 | 1.032 | 0.954 | 0.642 | 0.946 | 0.625 | 0.978 | 0.986 |

Tests' own time: I 5214 ms and 440 ms, P 4691 and 426, F 3382 and 283.
The twelve kernels: P and F within 2.2 percent of each other on every one
(walk F 0.990 of C, 0.968 in instructions). Spread of the twelve kernels: s
= 0.0256 in ms, 0.0084 in cycles. Every arm's checksums and send counts are
the interpreter's and every test passed. The development tests have no
wait of their own: their largest tests (`DevClientTest>>testTheLogsAre...`,
`TypeServiceTest>>testLiveRechecks`) scale with the arm in I, P and F alike
(`part1/item1/scan/`), so none is left out.

The main session's look held: P 0.90 and F 0.65 of interpreted on the
kernel's tests, P with more instructions than interpreted.

### Item 2: where P's time goes

A counting build (`patches/count.py`, `count.diff`, `CountBuild.swift`):
every wrapper's answer by slot and outcome, `nativeContinue`'s outcomes,
each crossing by callee and by native caller, native entries by reason,
the interpreter's activations of bound and unbound methods, and the time
inside native code per worker (`KAJO_COUNT_MAP=1` for the table, without it
the time alone). Tables: `part1/item2/tables-P-ktests.md`,
`tables-P-dtests-map.md` (raw: `count-P-*-map.txt`).

**The engines.** Inside native code P spends 1.83 s of the kernel's tests'
4.78 s in the driver (38 percent; three runs, `part1/item2/split1` to
`split3`), F 3.53 of 3.53 s. P runs the interpreter for 62 percent of its
time.

**The interpreter runs bound code.** In the kernel's tests the interpreter
activated bound methods 30.0 million times and bound blocks 5.6 million
times, against 7.1 million unbound methods and 4.5 million unbound blocks.
A bound method called from interpreted code runs interpreted: no engine
calls the other. The most: `Behavior>>superclass` 3.7 million, a block of
`Collection` 2.2 million, `Magnitude>>between:and:` 2.0 million,
`False>>not` 1.6 million. The development image's tests: 5.2 million bound
against 1.2 million unbound methods.

**Slow calls by wrapper and outcome**, the kernel's tests (48.2 million):
special `=` with an object receiver 12.3 million (nil: a crossing), the
primitive helper 9.4 million (go on), special `at:put:` 7.4 million and
`size` 6.4 million (go on, the VM's fast path), `pushClosure` by the VM 5.2
million, the VM's return 1.9 million (fn), VT_SEND_SLOW to an unbound
method 0.85 million (nil), special `at:` 0.77 million and `=` on a
Character 0.77 million (nil), non-local return 0.75 million.

**Crossings.** 16.66 million into an unbound callee (all `nogroup`), 51 769
returns into an unbound caller. By callee: **one method makes half**
(`Symbol>>=`, 73.1 percent), **five make nine tenths**. The top twenty:

| # | callee | crossings | share | kind |
|--:|---|--:|--:|---|
| 1 | `Symbol>>=` | 12 172 976 | 0.731 | special-send fallback, `^self == anObject` |
| 2 | `OrderedCollection>>size` | 1 112 635 | 0.067 | special-send fallback, one line |
| 3 | `Character>>=` | 769 377 | 0.046 | special-send fallback, `^self == anObject` |
| 4 | `OrderedCollection>>at:` | 756 247 | 0.045 | special-send fallback, a bounds check and `at:` |
| 5 | `BytecodeGenerator class>>literal:sameAs:` | 266 405 | 0.016 | the compiler, recursive, callee of a callee |
| 6 | `Parser>>value` | 266 234 | 0.016 | accessor-like, `^scanner value` |
| 7 | a block of `Smalltalk class` (`isMeta isObsolete`) | 195 466 | 0.012 | block body |
| 8 | `MessageNode>>setReceiver:selector:arguments:` | 160 822 | 0.010 | initializer, callee of a callee |
| 9 | `String>>=` | 147 492 | 0.009 | special-send fallback |
| 10 | `BytecodeGenerator class>>opcodes` | 135 950 | 0.008 | a literal Array, callee of a callee |
| 11 | a block of `Compiler` (`arguments do: source`) | 119 601 | 0.007 | block body |
| 12 | a block of `Compiler` (`arguments do:`) | 119 166 | 0.007 | block body |
| 13 | `OrderedCollection>>setCapacity:` | 69 768 | 0.004 | initializer |
| 14 | `Pragma class>>note:in:` | 62 779 | 0.004 | the compiler |
| 15 | `Dictionary>>at:put:` | 53 554 | 0.003 | collection |
| 16 | `HashedCollection>>growIfNeeded` | 50 719 | 0.003 | collection |
| 17 | a block of `BytecodeGenerator class` | 38 124 | 0.002 | block body |
| 18 | `WriteStream>>setOn:` | 31 658 | 0.002 | initializer |
| 19 | a block of `Json class` | 17 548 | 0.001 | block body |
| 20 | `Dictionary>>at:` | 15 900 | 0.001 | collection |

By native caller, one block makes 67 percent: `[:e | e = anObject]` in
`Collection>>includes:` sends `=` to Symbols and Characters. The subset
rule takes callees from `send` instructions only, so no implementor of a
special selector (`=`, `size`, `at:`) is ever a callee: the first four
rows, 89 percent of the crossings, are that. The rest are mostly callees of
callees. The development image's tests cross 0.73 million times,
`Character>>=` 67 percent, eight methods nine tenths.

**Native entries by reason**, the kernel's tests: at a return into a
marked native caller 16 658 773, at a poll 49 276, at a slice's start 9822.

**One round trip** (`micro/*.kasm`, 20 million iterations, five rotated
runs, `part1/item2/micro-raw.txt`, `scripts/micro.sh`), per iteration with
the base kernel taken away:

| kernel | interpreted | native to native | a crossing | F's way |
|---|--:|--:|--:|--:|
| `send` (a send to `SmallInteger>>ident`) | 127 ins, 21 cyc | 116 ins, 13 cyc | 690 ins, 111 cyc | - |
| `eq` (special `=` on Symbols) | 294 ins, 55 cyc | - | 768 ins, 125 cyc | 392 ins, 52 cyc |

A crossing costs about 563 instructions and 90 cycles more than an
interpreted send. Its path: the native send's slow side (`k_send_rest`,
VT_SEND_SLOW, `nativeSendSlow` 262 instructions of code, `invoke`),
`nativeContinue` (205, `markCaller` inlined) answering nil, the native
code's return to `kajo_enter`, the driver (142) restoring and resolving the
frame again, `interpret` entered (1403 instructions of code; its prologue
and epilogue on every entry), the callee, `returnSlow` (190) and
`interpreterReturnsToNative` (49), `interpret` left, the driver restoring
and entering native code. The counts are each function's static size
(`part1/item2/disasm/`), not the path's. F's special `=` through
VT_SPECIAL costs more instructions than the interpreter's (392 against 294).

### Item 3: where F's time goes

`part1/item3/tables-F-ktests-map.md` and `tables-F-dtests-map.md`. F enters
native code 616 times in the kernel's tests and crosses 797 times; the
interpreter activates 8 bound methods. Its instructions are 0.925 of the
interpreter's (the kernels: 0.15 to 0.66). Slow calls, 79.3 million:

| what | calls | share |
|---|--:|--:|
| special sends whose inline path does not apply (`=` on objects 14.9 M, `size` 11.8 M, `at:put:` 11.3 M, `=` on Characters 1.1 M, `at:` 0.9 M, `value` on non-closures 0.8 M, the rest) | 41.8 M | 53 % |
| the primitive helper (VT_PRIM) | 21.6 M | 27 % |
| instructions the VM runs (`pushClosure` 7.7 M, `class` 3.3 M, `pushNewArray` 1.4 M, non-local return 0.9 M) | 13.3 M | 17 % |
| the VM's return | 2.5 M | 3 % |
| VT_INVOKE (block values) | 799 | 0 % |

`at:put:` and `size` never have an inline path in the lowering (they always
call the VM), and `=` has one for SmallIntegers only. What keeps F at 0.65
of interpreted: it calls the VM once every 740 instructions (79.3 million
calls in 58.3e9), and one such call (392 instructions for `=`) costs more
than the interpreter's own send. 24.8 percent of the helper's calls took `nativeContinue` after a
stop (5.36 of 21.58 million, `part1/item5/raw-B.txt`); in P 0.1 percent.

### Item 4: the rule

`rule.txt` (copy `part1/item4/rule.txt`), written at 01:04:30
(`rule-time.txt`), after item 1's control arms (ended 01:04:05) and before
any lever was built or measured; the first lever file,
`part1/item5/texts-subset.txt`, is from 01:12:28. Its clauses: two control
arms of the start in every run (M1); a run's spread from C2 over C, at
least 0.010 (0.020 for the development tests) (S1, S2); a gain on a test
row needs time and net cycles both under 1 minus the row's spread (G1); a
cost needs both over (C1); one of two, or within 0.005, is near, and a near
or a clause failed by less than the control moved gets one second run (N1);
at most 2 percent of the start's kernel-image text (3 435 092 bytes) for a
default, more is "passes on speed, over text" and goes to the owner (T1 to
T3); a lever chosen from one row's profile is judged on the other row
(X1); a lever guarded by "no stop since" is read under `--young stw` too
(Q1).

### Item 5: the bounds

Runs A (01:16:26 to 01:39:46), B (second runs and the F-based arms) and Q
(`--young stw`, a 1024 KB nursery for the kernels), each five rotated runs
with C and C2 the start (`part1/item5/raw-*.txt`, `table-A.md`,
`table-B-P.md`, `table-B-F.md`, `table-Q-P.md`, `table-Q-F.md`;
`scripts/judge.py`). Every lever arm's checksums and send counts are the
start's and every test passed, but for Hl's first form. Text and
crossings: `texts-subset.txt`, `texts-more.txt`, `crossings-A.md`.

| lever | what it trusts | ktests time/C | cycles/C | dtests time/C | crossings (ktests) | kernel text | over start | dev text | verdict |
|---|---|--:|--:|--:|--:|--:|--:|--:|---|
| Spe: callees through `=` `~=` `size` `at:` `at:put:` too | nothing (a subset) | 0.906 | 0.901 | 0.947 | 1.81 M | 3 514 032 | +2.3 % | 4 698 804 | over text (T3), run B |
| Sp: callees through every special selector | nothing | 0.904 | 0.901 | 0.931 | 1.54 M | 3 593 928 | +4.6 % | 4 778 732 | over text (T3) |
| PK: the 13 callees named by 99 % of the kernel tests' crossings | nothing; judged on dtests | 0.878 | 0.875 | 0.969 | 0.79 M | 3 468 984 | +1.0 % | 4 652 312 | **passes** (A and B) |
| PD: the 27 named by 99 % of the development tests' | nothing; judged on ktests | 0.899 | 0.896 | 0.918 | 1.47 M | 3 477 752 | +1.2 % | 4 694 808 | **passes** (A) |
| D2: callees to depth 2 | nothing | 0.957 | 0.955 | 0.826 | 16.89 M | 4 271 760 | +24.4 % | 6 019 576 | over text |
| D2s: depth 2 with specials | nothing | 0.849 | 0.846 | 0.701 | 0.59 M | 4 455 912 | +29.7 % | 6 198 344 | over text |
| D3s: depth 3 with specials | nothing | 0.804 | 0.798 | 0.685 | 0.32 M | 5 102 004 | +48.5 % | 7 189 544 | over text |
| B40000: the closure in breadth order, 40 000 bytecode bytes | nothing | 0.803 | 0.796 | 0.910 | 0.32 M | 4 984 064 | +45.1 % | 5 565 924 | over text |
| CLs: the closure with specials | nothing | 0.749 | 0.743 | 0.655 | 0.02 M | 5 462 088 | +59.0 % | 8 507 224 | over text, run B |
| SS: a special send whose VM fast path cannot apply is a native send (cheating build) | `specialSend` is a plain send of the selector when its fast path answers nil (`Special.swift`) | 0.992 | 0.990 | 0.972 | 16.70 M | 3 769 352 | +9.7 % | 5 043 608 | near twice: does not pass |
| SS with Spe | as both | 0.857 | 0.852 | 0.923 | 1.82 M | 3 855 444 | +12.2 % | 5 131 164 | over text |
| SS on F (against F) | as SS | 0.924 | 0.918 | 0.931 | - | 12 724 976 | +5.9 % of F's | 19 343 532 | over text |
| E: `nativeContinue`'s early answer with the token | no stop and no step since the frame was checked | 0.999 | 0.998 | 0.980 | - | 0 | 0 | 0 | near twice: does not pass |
| Hl: a lean `primitiveSend` in the helper (second form) | no stop since the check, registers unmoved | 1.020 | 1.019 | 1.006 | - | 0 | 0 | 0 | COSTS ktests |
| R: the token refreshed in `nativeContinue` | the frame found a resume point there | 1.005 | 1.004 | 0.992 | - | 0 | 0 | 0 | COSTS `st-closures` (1.316) |

Kernels: no subset lever costs a kernel (`alloc` near in run A for three,
none in run B). E reads `st-closures` 0.933 and 0.934. R costs
`st-closures` 1.32 in A, B and Q, on P and on F (the known sensitivity of
that function). Hl's second form reads `alloc` 0.948 and `walk` 0.987.

Under stops (run Q, `table-Q-P.md`): the helper's calls that took
`nativeContinue` after a stop, P: `walk` 31 percent, `alloc` 74 percent,
the kernel's tests 0.1 percent; F: `walk` 20, `alloc` 74, the kernel's
tests 34, the development tests 14. R takes every one to 0 and gains
`alloc` 0.966 and `walk` 0.990 under stops; E and Hl change nothing there.
No lever guarded by "no stop since" gains on a test row with or without
stops.

### The starting positions

1. **Wrong as written.** The 16.7 million round trips are there and each
   costs about 563 instructions more than an interpreted send, but removing
   89 percent of them (Spe) takes P from 1 to 0.906 of C while F is 0.721:
   about a third of P's loss. The rest is the interpreter running code,
   bound code included (30 million interpreted activations of bound
   methods), because a bound method called from interpreted code runs
   interpreted. "P/I 0.90 with 1.05 of the instructions" is both.
2. **Held.** The closure with specials removes all but 22 000 crossings
   for +59 percent of text (F is +250) at 0.749 (F 0.721). The knee: Spe
   +2.3 percent at 0.906, D2s +30 at 0.849, D3s +49 at 0.804, the closure
   +59 at 0.749. Depth without specials (D2) removes no crossing on the
   kernel's tests.
3. **Not decided.** The ceiling of any cheaper crossing is about 10 percent
   of the kernel's tests' cycles (16.66 million times 90 cycles of 15.4e9);
   binding the five callees takes the same crossings away for 1 to 2
   percent of text (PK 0.878). No cheaper crossing was built.
4. **Wrong.** VT_INVOKE makes 799 of F's 79.3 million slow calls. Special
   sends that miss their inline path make 53 percent; the primitive helper
   27; instructions the VM runs (`pushClosure`, `class`) 17.
5. **Held.** E does not gain on either test row (0.999, 0.980, near twice)
   and Hl as built here costs 2 percent on the kernel's tests.
6. **Held.** F loses 25 to 34 percent of the helper's early answers to
   stops on the kernel's tests, P 0.1 percent; refreshing the token recovers
   them and does not move F's tests (1.001 and 0.996), and costs
   `st-closures` a quarter.
7. **Held in direction, not in cause.** The development tests read P 0.966
   and F 0.642 of interpreted, but they cross only 0.73 million times; the
   interpreter running bound methods (5.2 million activations) is most of
   their loss.

### Where the brief was wrong

- "16.7 million round trips, each some hundreds of instructions" is right,
  but the crossings are not most of the loss (position 1).
- The subset's callees miss every implementor of a special selector; the
  brief's description of the rule ("every implementor of a selector that a
  looping method or its blocks send") is true of `send` only.
- "Most slow calls in F are block `value`s through VT_INVOKE": none are.

### Recommendations for parts 2 and 3

- Part 2 builds, as the default: the subset counting special selectors as
  sent, limited to `=`, `~=`, `size`, `at:` and `at:put:` (Spe), **if the
  owner accepts +2.3 percent of text** (T3 puts it to the owner; it is the
  rule-based form of PK, which passes within 2 percent but is a list of
  names from one profile). Recommended: Spe, as an option first, with the
  owner asked whether it becomes the default.
- Part 2 offers the closure with specials as a `kajo aot` option that no
  default chooses (+59 percent of text, 0.749), with the table of text
  against time for the owner.
- A further measurement, not a lever yet: why the interpreter runs bound
  methods (a bound method called from interpreted code). A rule that lets
  the interpreter enter native code at a send to a bound method would be a
  change of rule 5 ("neither engine calls the other") and is the owner's.
- SS on F (0.924 at +5.9 percent of F's text) is the lever for F's own
  slow calls and for a tier that compiles in the process; it is not built
  for P, where it reads near.
- E, Hl and R are not built. R is the only form that recovers the early
  answers after stops and it costs `st-closures` a quarter.
- Part 3 runs the kernel's tests through the shell on the devices with
  the built lever, by the rule's R2.

### Deviations

- The "tools' tests" row is the development image's own 95 tests (tools/
  and types/), not the tools' tests alone (34) and not the whole image
  (366, which repeats the kernel's).
- PK and PD name methods only; the block methods in their profiles were
  left out, because a block's oop is not the same in the other image.
- Hl was built twice; the first form's run A numbers are a broken variant
  and are not read.
- The budget lever is in bytecode bytes of the methods added, not in text.

### Not done, not verified

- No cheaper crossing was built; the per-part instruction counts of the
  round trip by path.
- Which primitive moves the registers that Hl's first form trusted.
- The levers on a device; the levers on Linux.
- The F-based subset levers (subsets are of P).

### Found, not this module's

- F's special `=` through VT_SPECIAL costs more instructions than the
  interpreter's (392 against 294 a send); `at:put:` and `size` never have
  an inline path in the lowering.
- `Collection>>includes:` is a block over `anySatisfy:` that sends `=`;
  12 million of its sends in the kernel's tests are Symbols.

### Open questions

1. Is +2.3 percent of text acceptable for the subset that counts five
   special selectors as sent (Spe: 0.906 on the kernel's tests, 0.947 on
   the development tests)? Recommended yes, as the default.
2. Does the closure with specials ship as an option no default chooses
   (+59 percent, 0.749)? Recommended yes.
3. Should the interpreter enter native code at a send to a bound method
   (a change of rule 5)? Recommended: measure first, in a module of its
   own.

## Parts 2 and 3 as revised after part 1

By the main session, 2026-12-10, from part 1's files and a rerun of its
own (`docs/decisions/93-product-config-part-1.md`,
`~/kajo-scratch/product-config/verify/`). This section is what a build
agent builds; where it differs from "Parts" above, this section holds.
The owner may reverse each choice.

### What part 1 changed

- The crossings are a tenth of the kernel tests' cycles and a third of
  P's distance to F. Nine tenths of them are four fallbacks of special
  sends (`Symbol>>=`, `OrderedCollection>>size`, `Character>>=`,
  `OrderedCollection>>at:`), which the subset never compiles because it
  takes callees from `send` instructions only.
- The other two thirds is the interpreter running code, bound methods
  among it: a method called from interpreted code runs interpreted. That
  is ADR 0015's rule ("the interpreter leaves for native code only in
  `pollSlow` and `returnSlow`"), and changing it is the owner's.
- Three special selectors (`=`, `size`, `at:`) give what five give on
  the kernel's tests: 0.904 of P in time, 0.903 in cycles, 1.77 million
  crossings, 3 488 300 bytes of text on the kernel image (+1.55
  percent). The main session's rows, kernel's tests only.
- E, Hl, R and SS do not pass. PK and PD pass and are lists of names.

### Part 2: build (a build agent; the core tier)

The rule is `~/kajo-scratch/product-config/rule.txt`, as written; C and
C2 are this part's starting commit (R1).

**Step 0**, as proposed above, each with its forcing test first and in a
commit of its own: `markedSend`'s handler held across the Message's two
allocations; a test that steps a Process through primitive 158 from
native code against the helper's token, with `goOnIgnoresStops` as its
broken variant. The hold is built only if its forcing test fails on the
starting commit.

**Step 1: the subset follows special sends.**

- `AOTSubset` learns two things: which special selectors count as sent
  by a looping method and its blocks (their implementors become callees
  as a `send`'s do), and how deep callees are followed (1 today; a
  number; all). `kajo aot --subset` spells both; a bad value is refused
  with a line that names what it takes. The spelling is the agent's.
- **The default candidate**: the special selectors `=`, `size` and
  `at:`, depth 1. It is read by the rule on its real build, five rotated
  runs with C and C2. It becomes `kajo aot`'s default (and so a
  generated app's and the shells' `native=1`) only if it GAINS on the
  kernel's tests and on the development tests (both, because the three
  were chosen with the kernel tests' profile in view), COSTS no kernel
  and no test row, and its text on the kernel image is at most 3 503 793
  bytes (2 percent over 3 435 092). Its text on the development image
  and on the Sample's image is printed beside it.
- If it passes: the default changes in one commit with
  `scripts/native-sends.txt` regenerated if a count moved (the checksums
  shown equal, the reason said), `native-cc`'s ceilings moved only if
  the new text passes one (the reason said), and every doc line that
  describes the subset rule corrected.
- If it does not pass: it stays an option, the default stays, and the
  table goes to the owner.
- **The closure with every special selector** is built as an option that
  no default chooses, with its row (text and both test rows).
- Tests: the options' parse, their round trip through
  `loweringArguments` and a refusal for a bad value; a program whose
  loop sends `=` to Symbols and `size` and `at:` to an
  OrderedCollection, asserted by counters to cross (`toInterpreterUnbound`)
  under today's rule and not under the new one, and to answer the same
  under both; the old rule is the new test's broken variant. The random
  programs and the three native gates run under the new default.

**Step 2: measure only, nothing of it committed but the doc.** The
ceiling of letting the interpreter enter native code when it activates
a bound method.

- A cheating build in a scratch clone, on top of step 1's default. The
  form is the agent's; it says what it trusts and what it skips.
- Arms in one rotated run: C and C2 (the part's start), S (step 1's
  default), S with the cheat, and I with the cheat's check compiled in
  and no module bound (what the check costs interpreted code). Rows: the
  twelve kernels, the kernel's tests, the development tests.
- Beside the times: interpreted activations of bound methods and native
  entries by reason, before and after; and what the check adds to
  `interpret` and to the send path, read in the disassembly.
- Its output is a table and one paragraph for the owner's question.
  Nothing is built from it in this module.

**Step 3: the gates**, as the prompt lists them, the tier on the final
code commit.

### Part 3: the devices (a build agent of its own, after part 2 is verified)

The kernel's tests through the shell on the iPhone and the iPad,
interpreted against `native=1`, the start's module against step 1's
default in one bundle where the shell allows it, in both orders, by the
rule's R2 with the thermal state, the cycles and the clock of each
launch. If step 1's default did not change, part 3 reads the option.

### Not built in this module

A list of method names from a profile (PK, PD); a cheaper crossing; E;
Hl in either form; R; SS (kept for the tier that compiles in the
process); inline `at:put:` and `size`; the interpreter entering native
code at a send (step 2 measures its ceiling only).

### Questions

1. For the owner, asked again with step 2's ceiling: should the
   interpreter enter native code when it activates a bound method? It
   changes ADR 0015.
2. Built as recommended: three special selectors and not five (the same
   gain at +1.55 percent of text against +2.3).
3. Built as recommended: the closure as an option no default chooses
   (question 2 above).

## Part 2 as built

Built 2026-12-10 by a build agent from
`~/kajo-scratch/product-config/prompt-part-2.md`, start bf90da3 (product
code 36da6c1), the Mac mini, swift.org 6.4.2 first on PATH, release builds,
1 worker. Raw files are under `~/kajo-scratch/product-config/part2/` and are
named relative to it. The rule is `rule.txt` as written; no addendum. C and
C2 are bf90da3's build (`builds/start`, its own `kajo aot`).

### Not met, or weaker than asked, said first

- **`arith` reads slower in every run with no change to its module.** The
  default candidate's `arith` row is near a cost in both of step 1's runs
  (1.038 and 1.032 of C in time, 1.008 and 1.001 in cycles) and step 2's
  run reads it a cost by the letter (1.028 and 1.010 against bounds of
  1.0225 and 1.010). `arith`'s module is C's byte for byte
  (`cmp`), its instructions 1.000 to 1.001, its fastest launch 1.000 to
  1.004: what differs is the `kajo` binary. By N1 the second run decides
  and it read near, so the rule does not read a cost; the third reading is
  said here. `arith` is one of decision 90's three rows that read 0.7 to
  1.8 percent slower at equal instructions in two A/Bs.
- **The step test through primitive 158 shows no fault, and its broken
  variant fails only on the helper's counter.** With `goOnIgnoresStops`
  the helper answers "go on" after the step (`primAfterStop=0`) and the
  stepped frame runs natively until its next poll, where the countdown of
  1 that primitive 158 set stops it as it would have: the answer (42) and
  the step's stop are the head's. No program was found in which the
  broken variant answers wrong.
- **Step 2's cheat passes but its check is not a product form.** The
  check (one load of the worker's native table and a branch, in `invoke`
  after the inline activation) passes the new frame's registers by memory
  to the out-of-line half, so the compiler stores them on every
  activation and `interpret` grows from 1403 to 1541 instructions. What
  it costs interpreted code (IX over I) is that form's cost, not a
  ceiling of the check's.
- **The machine was not silent**: `mediaanalysisd` at about one core at
  the start of step 1's first run, `lghub_updater` and `trustd` at a
  tenth to a quarter at others (each raw file's `# start` and `# end`
  lines).
- No device was driven (part 3 is another agent's) but through the tier's
  `matrix-iphone` gate.

### Step 0: the core's two owed items

**`markedSend` holds its `doesNotUnderstand:` handler** (b974ac7 the hook
and its forcing test, 33eb8f2 the fix). `markedSend`
(`ObjectModel/Frames.swift`), a send the VM makes with a marker, looks up
`doesNotUnderstand:` when the receiver does not understand the selector
and held the handler as a raw word across the Message's two allocations.
The hook kind `markedHandlerHookKind` (5) sits after the lookup and
before the allocations; `Tests/KajoVMTests/Interpreter/MarkedHandlerTests.swift`
holds worker 1 there through a `store_ivar` into a read-only Cell whose
class has no `modificationForbiddenAt:value:`, replaces the handler and
collects, the shape of `DNUHandlerTests`. On b974ac7 (the hook alone) the
interpreter's run printed `marked-handler before release:
engine=interpreter freed=true landed=false tries=300` and trapped at
`KajoVM/ObjectMemory.swift:325`, 3 of 3 (`step0/marked-seam-1.txt`,
`marked-seam-interp-2.txt`, `-3.txt`; the seam's diff
`step0/marked-seam.diff`); the native run read `freed=false answer=7` (a
module bound at start keeps its methods as roots,
`marked-seam-native-1.txt`). The fix holds the handler in
`Worker.primitiveMethod` across the allocations and reads it back, as
`doesNotUnderstand` does since decision 92; no primitive runs there
(`markedSend` is called from bytecodes and at a Process's resume). On the
head both engines read `marked-handler: engine=interpreter fired=true
freed=false landed=false tries=0 parks=3 answer=7`, 3 of 3
(`step0/marked-head-1.txt` to `-3.txt`). The broken variant by hand
(`KAJO_MARKED_HANDLER_BROKEN=1`, `primitiveMethodNotARoot`): `freed=true`
and the trap (`step0/marked-broken.txt`). No worker offset moved.

**A step through primitive 158 from native code** (9f4f77f, a test only).
`Tests/KajoVMTests/Native/StepTokenTests.swift`: a Process steps itself
into from a native frame; `primStep:frame:` is a primitive method with
native code, so it runs in the primitive helper (`k_prim`, VT_PRIM).
Primitive 158 bumps `Worker.goOn.stops`, the helper takes
`nativeContinue`, which hands the stepped frame to the interpreter. On the
head: `step-token: answer=42 stepStops=1 toInterpreterStepping=1
primCalls=3 primGoOn=1 primAfterStop=2 primOther=0`, 3 of 3
(`step0/step-head-1.txt` to `-3.txt`). The broken variant by hand
(`KAJO_STEP_TOKEN_BROKEN=1`, `goOnIgnoresStops`) runs the same checks and
fails on `r.goOn.primAfterStop >= 1` with `primGoOn=3 primAfterStop=0`
and the same answer and stop (`step0/step-broken-1.txt`).

### Step 1: the subset follows special sends

**The option** (c5ec2f0). `kajo aot --subset
loops|callees[,special=<selector>|all]...[,depth=<n>|all][,no-accessors][,max=<bytes>]`
(`AOTSubset.parse`, `spelling`, `Sources/KajoAOT/Options.swift`). With
`callees`, a special send of a named selector counts as a send of it: its
implementors become callees as a `send`'s do. `depth=` follows callees
that many levels (1 is the rule before; `all` the closure). A special
selector is found through the image's special-selectors table
(`Image.nativeSpecialSelectors`, `Native/NativeInput.swift`), which
`AOTLowering.object` and `units` now take, never by a method's name. A bad
value is refused with one line (`AOTSubset.usage`):
`--subset takes loops or callees[,special=<selector>|all]...[,depth=<n>|all][,no-accessors][,max=<bytes>];
special= and depth= need callees, <n> is 1 or more, and <selector> is one
of + - * < > <= >= = == / // \\ ~= ~~ at: at:put: size class value value:
value:value: isNil notNil`. `loweringArguments` writes the rule back as
`--subset callees,special==,special=at:,special=size` and reads back equal.
What reads `AOTSubset`: the tests' `NativeTest.options` (every method, as
before), `KAJO_AOT_OPTIONS` (through `AOTOptions.parse`), the fuzz mode
(every method), the generator's templates (no options: the default) and
`apps/Shared/build-images.sh` (no subset option): none needed a change but
the image's table passed to `AOTLowering`.

**Tests** (`Tests/KajoVMTests/Native/SubsetSpecialsTests.swift`): the
options' parse, round trip and eight refusals; a loop whose `=` (two
different Symbols), `size` and `at:` (a collection class of its own) all
fall back, under the rule before and under the candidate
(`step1/subset-tests-1.txt`):

    subset-specials: rule=interpreted answer=19000 bound=0 unbound=0 toInterpreterUnbound=0 nativeEntries=0 sends=3003
    subset-specials: rule=callees answer=19000 bound=23 unbound=29 toInterpreterUnbound=2000 nativeEntries=2002 sends=3003
    subset-specials: rule=callees,special==,special=at:,special=size answer=19000 bound=26 unbound=26 toInterpreterUnbound=0 nativeEntries=1 sends=3003
    subset-specials: rule=callees,special=all,depth=all answer=19000 bound=26 unbound=26 toInterpreterUnbound=0 nativeEntries=1 sends=3003

The rule before is the broken variant, by hand
(`KAJO_SUBSET_SPECIALS_BROKEN=1`): it fails `r.bound > old.bound` and
`r.crossings < 100` (`step1/subset-broken.txt`).

**The default candidate by the rule** (`=`, `size`, `at:`, depth 1). Two
rotated runs of five, arms I, C, C2, S3 (the candidate), S2 (`=` and
`size`, a row for the owner) and CL (the closure with every special
selector), rows the twelve kernels, the kernel's 268 tests and the
development image's 95 (`step1/raw-1.txt` 02:41:30 to 02:51:43,
`raw-2.txt` 02:51:58 to 03:02:01; `step1/table-1.md`, `table-2.md` by
part 1's `judge.py`; `scripts/measure.sh`, `mkarm.sh` and `kmods.sh` are
part 1's copied with part 2's paths). M4: every arm's checksums and send
counts are C's and every test passed, both runs. Spread: run 1 s = 0.0272,
s_c = 0.010, ktests 0.010/0.010, dtests 0.0336/0.020; run 2 s = 0.0216,
s_c = 0.010, ktests 0.010/0.010, dtests 0.020/0.020.

| arm | run | ktests time/C | net cycles/C | dtests time/C | net cycles/C | crossings (ktests, run 1) | kernel text | dev text | Sample text |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|
| C (start) | | 1 | 1 | 1 | 1 | 16 695 253 | 3 435 092 | 4 618 400 | 3 435 232 |
| S3: `=` `size` `at:` | 1 | 0.906 | 0.904 | 0.938 | 0.943 | 1 773 281 | 3 488 300 (+1.55 %) | 4 673 072 | 3 488 444 |
| | 2 | 0.906 | 0.904 | 0.941 | 0.944 | | | | |
| S2: `=` `size` | 1 | 0.914 | 0.914 | 0.929 | 0.941 | 2 512 058 | 3 470 172 (+1.02 %) | 4 653 508 | 3 470 316 |
| | 2 | 0.917 | 0.914 | 0.961 | 0.958 | | | | |
| CL: the closure, every special | 1 | 0.749 | 0.744 | 0.665 | 0.662 | 22 130 | 5 462 088 (+59.0 %) | 8 507 224 | 5 462 228 |
| | 2 | 0.749 | 0.744 | 0.668 | 0.669 | | | | |
| C2 (control) | 1 | 0.999 | 0.998 | 0.966 | 0.986 | | | | |
| | 2 | 1.002 | 1.002 | 1.001 | 1.001 | | | | |

Clause by clause for S3: G1 on ktests (both under 1 - 0.010) and on
dtests (both under 1 - 0.0336 and 1 - 0.020 in run 1, 1 - 0.020 in run
2): GAINS in both runs. C1: no kernel and no test row COSTS in either run.
C2: `arith` near a cost in both runs (time 1.038 and 1.032 over 1 + s,
cycles 1.008 and 1.001 under 1 + s_c); N1's second run did not settle it,
so it stays "near", which is not a cost. T1/T2: 3 488 300 bytes on the
kernel image, +1.55 percent, under 3 503 793. P1: PASSES. Every other
kernel of S3 read 0.987 to 1.015 in time (fastest launches 0.991 to 1.008,
instructions 1.000 to 1.001). By the same rule S2 passes too (no near
kernel in run 2) and CL "passes on speed, over text" (T3). Geometric means
over the kernels (P3): S3 1.004 and 1.003, S2 1.003 and 1.002, CL 0.997
and 1.000.

**The default changed** (e42e60d). `AOTSubset.product` is `kajo aot`'s
default, so a generated app's module and the shells' `native=1` follow
it. `scripts/native-sends.txt` is unchanged: no golden kernel's native
sends moved under `lowered-subset` (`step1/golden-subset-1.txt`, rc 0, and
`gates/native-golden.txt`): the candidate compiles no more methods of the
kasm kernels (`arith`, `fib` and `storeheavy` lowered the same methods),
and on the three Smalltalk kernels the methods it adds take no native
send of the run.
`native-cc`'s ceilings (3 529 637 and 3 529 812) are unchanged: the new
text is under both (`gates/native-cc.txt`: `size lowered-subset: kernel
image 3488300 text bytes, Sample image 3488444` and `ok: under the
ceilings`). The lines that describe the rule: `kajo aot`'s help
(`Sources/kajo/main.swift`), `AOTOptions.subset`'s comment, and a Built
note in ADR 0015. The historical lines of `docs/modules/aot-product.md`
and decision 37 describe the rule of their day and are not changed.

### Step 2: the ceiling of the interpreter entering native code at a bound method (measured only)

**The cheat** (`patches/cheat.py`, its diff `patches/cheat.diff`, on
e42e60d, `patches/cheat.commit`; built in `builds/cheat`, a `git clone
--local`, removed before the hand-back; never committed). In `invoke`
(`Interpreter/Send.swift`), after the inline activation of a method with
no primitive, a load of the worker's native table and a branch; with a
module bound, `cheatActivated` (out of line) leaves the interpreter at the
new frame's pc 0 for the driver, which enters the method's native code
there (pc 0 is a resume point of every group, at depth 0; the driver's own
`nativeResume` decides). It trusts that a complete frame at pc 0 with its
registers saved is a valid hand-over. It skips: wrappers inside native
code (`inNative`), a Process that steps (and the driver checks again),
activations at the host frame (a Process's first), an activation that
overflowed the stack, block activations (`activateClosure`), and
activations from `markedSend` and a failed primitive, which call
`activate` directly. A stop needs nothing of it (the driver enters at a
safe point and takes the early answer's token there); a suspended Process
is never activated; a method bound late is read through the same line
the driver reads. Its counters by `KAJO_CHEAT_ENTER` (1 counts only, 2
enters) on the native line.

**What it changes** (`step2/counts.txt`; S3's modules):

| row | interpreted activations of bound methods | of unbound | native entries | at a return | at a poll | at an activation | crossings into an unbound callee |
|---|--:|--:|--:|--:|--:|--:|--:|
| ktests, S3 | 30 426 723 | 2 776 934 | 1 773 090 | 1 716 705 | 54 519 | - | 1 772 117 |
| ktests, S3 with the cheat | 8 500 558 (all entered) | 1 911 872 | 15 549 216 | 7 046 859 | 5 | 8 500 558 | 15 547 423 |
| dtests, S3 | 5 400 272 | 297 824 | 144 874 | 133 075 | 11 703 | - | 144 852 |
| dtests, S3 with the cheat | 747 711 (all entered) | 137 474 | 1 203 414 | 455 622 | 4 | 747 711 | 1 203 337 |

Every interpreted activation of a bound method the cheat sees is entered
(none skipped for stepping or for no resume point); 574 and 5 at the host
frame; 21.1 and 1.8 million in wrappers. Entering the bound methods moves
the work native and multiplies the crossings into unbound callees by
nine: what native code sends to is mostly unbound.

**The times** (`step2/raw-1.txt`, 03:05:12 to 03:16:40, five rotated runs,
arms I and C, C2 bf90da3's, S e42e60d's `kajo` with S3's modules, SX the
cheat with S3's modules, IX the cheat with no module; `step2/table-1.md`
over C, `table-1-SX-over-S.md`, `table-1-IX-over-I.md`). s = 0.0225, s_c
= 0.010; ktests 0.010/0.010, dtests 0.0382/0.0209.

| arm | over | ktests time | ktests net cycles | ktests instr | dtests time | dtests net cycles | dtests instr | kernels |
|---|---|--:|--:|--:|--:|--:|--:|---|
| S | C | 0.903 | 0.901 | 0.911 | 0.932 | 0.936 | 0.959 | `arith` 1.028 (COSTS by the letter, see above), `walk`, `floats`, `st-ivars` near |
| SX | C | 0.882 | 0.877 | 1.008 | 0.774 | 0.780 | 1.027 | none costs, none near |
| SX | S | 0.977 | 0.973 | 1.106 | 0.831 | 0.833 | 1.071 | `ivars` 1.034, `st-sends` 1.026 near (one run) |
| IX | I | 1.014 | 1.012 | 1.039 | 1.024 | 1.018 | 1.042 | `arith` 1.029, `sends` 1.316, `storeheavy` 1.080, `floats` 1.035, `st-sends` 1.058 COST; `fib` 0.857, `ivars` 0.949, `st-ivars` 0.950 faster |

The kernels under SX are their S times (no kernel's interpreter activates
a bound method often enough). For the owner's question: the ceiling of
entering native code at the activation of a bound method is 0.977 of the
default on the kernel's tests and 0.831 on the development tests (0.882
and 0.774 of the start), with the crossings up ninefold; and in the form
measured it costs interpreted code 1.4 to 2.4 percent on the test rows
and up to 32 percent on a kernel (`sends`), with 3.9 to 13 percent more
instructions.

**What the check adds to the interpreter** (`step2/disasm/`, the
disassembly diff of e42e60d against the cheat, `builds/cheatbase` and
`builds/cheat`; `step2/interpret-size.txt`): `compared=411 same=393
differ=18 unpaired=1`. `interpret` 1403 instructions to 1541 (its stack
frame 0xb80 to 0xc30 bytes, `sp`-relative accesses 349 to 380), the
out-of-line `send` 191 to 205; every function that inlines `invoke`
differs (`pollAndSend`, `specialSend`, `doesNotUnderstand`, `superSend`,
`activationPrimitive`, `nativeSendSlow` and the rest). Inside `interpret`
the check is one `ldr` of the worker's native table and one `cbz`, but
the activations share one call site of `cheatActivated`, and the new
frame's six registers are stored to the stack before it. A product form
would pass them as scalars and keep the check out of `interpret`'s
register allocation; that form was not built.

Nothing of step 2 is committed but this text.

### Step 3: the gates

**The core tier** on e42e60d, the final code commit (03:03:34):
`check/gates.log`, `check-tier done core failed=0 9085s`, 21 gates, every
one `leftover=0` (8934 s before, `~/kajo-scratch/iphone-walk/part2/check/gates.log`).
Against the previous tier: `swift-test-load` 554 s (569), `tsan-load` 2856
s (2847), `native-golden` 179 (178), `native-kernel-test` 96 (97),
`native-cc` 138 (138), `test-release` 212 (207), `soak` 312 (326),
`linux` 972 of 3600 (988), `new-check` 296 (295), `seeded` 225 (45: the
seeded build compiled the changed core files again; its tests took 40 s).
The VM shard 586 tests (577; the nine new: two `MarkedHandlerTests`, one
`StepTokenTests` and three `SubsetSpecialsTests` run, three by hand and
skipped), the compiler shard 183, the tools 39; no sanitizer report in any
shard; the Linux VM pieces 592 tests (583) plain and loaded. Every fuzzer
`libFuzzer build: ok`. No THIN or PAST margin (`check/margins.md`). The
matrices (`check/bar-mac.md`, `bar-iphone.md`, `shell-report.py --bar`
over every raw row): no launch failed, no checksum not ok, no fallback; the
oracle ring rows (`young=stw`) missed 3, 3 and 5 frames of 1200 on the Mac
and 6, 6 and 1 on the iPhone; the hog rows with the budget off miss by
design. The tier's A/B (`check/ab/table.md`, interpreted, bf90da3 against
e42e60d): at 1 worker every kernel 0.988 to 1.012 with instructions 1.000;
`arith`, `ivars` and `st-ivars` read 1.004, 0.997 and 1.001 (decision
90's three near rows; not near here); at 8 workers `st-ivars` 1.100 at
instructions 1.003 and `st-sends` 0.928, the second side's known spread.

**By hand, all after the final code commit** (`gates/byhand.log`, from
03:20:44; the commit is 03:03:34): `just arc-check` 03:21:46 (`names: 162
of 162 found`, no retain or release, one jump table); `native-golden`
03:24:45, `native-kernel-test` 03:26:21 (the kernel's tests with 1620 of
3554 methods bound, 1207 generated), `native-cc` 03:28:38 (`size
lowered-subset: kernel image 3488300 text bytes, Sample image 3488444`,
under both ceilings); `env NATIVE_CONFIGS=lowered scripts/native-check.sh
late` 03:30:20 rc 0; `just ios-check` 03:30:40 rc 0; `just apps` 03:33:05
(0 errors, 0 warnings, both); `just new-check` 03:38:01 (`new-check: ok`;
the generated app's module `generated=1207`); the Linux pieces `build
golden kernel-test stop vm-tests` 03:48:08 (592 tests, 0 failed); the new
and changed suites under ThreadSanitizer beside twelve busy loops 03:49:09
(`MarkedHandlerTests`, `StepTokenTests`, `SubsetSpecialsTests`,
`AOTProductTests`, `LoweringTests`, `DNUHandlerTests`,
`PrimitiveMethodTests`: 42 tests passed, `loops_alive=12/12 reports=0`);
the disassembly diff of bf90da3 against e42e60d 03:51:05
(`gates/disasm/list.txt`): `functions compared=410 same=409 differ=1
unpaired=1`. `interpret` is the same instruction for instruction; the one
function that differs is `markedSend` (the hold and the hook, step 0), the
unpaired one `markedHandlerHookAt` (the hook's out-of-line half). No
offset any checked function reads moved. `just model-check`: no model
changed (the tier ran it, 41 s).

### Added, each with one quoted run

- `markedHandlerHookKind` (5) and `markedHandlerHookAt`
  (`Native/NativeState.swift`, `ObjectModel/Frames.swift`): the test hook in
  `markedSend`; `MarkedHandlerTests` above.
- `KAJO_MARKED_HANDLER_BROKEN=1`, `KAJO_STEP_TOKEN_BROKEN=1`,
  `KAJO_SUBSET_SPECIALS_BROKEN=1`: the three broken variants by hand,
  quoted above (`step0/marked-broken.txt`, `step0/step-broken-1.txt`,
  `step1/subset-broken.txt`).
- `--subset ...,special=<selector>|all,...,depth=<n>|all`,
  `AOTSubset.specials`, `depth`, `parse`, `spelling`, `usage`, `product`,
  `specialNames`; `Image.nativeSpecialSelectors`; the `specialSelectors:`
  argument of `AOTLowering.object` and `units`. Quoted: `kajo aot` on the
  kernel image with no option (`step1/default-check/gen.txt`):
  `options=--float-path_--hot-special_--fuse-compare_--split-store-check_--cold-send-helper_--subset_callees,special==,special=at:,special=size
  methods=1207`, text 3 488 300; with `--subset
  callees,special=all,depth=all` 2203 methods, 5 462 088
  (`step1/texts.txt`).

### Deviations

- The rule's N1 allows one second run; step 2's run read the default's
  `arith` a third time, with another binary (e42e60d's) and the same
  module, and the reading is said above rather than counted.
- Step 2 is one run, not two: it is a measurement for the owner, not a
  lever read for building.
- The step test is a test of the rule (the helper's answer after the
  step), not of an answer: no program was found whose answer the broken
  variant changes.
- `MarkedHandlerTests` reuses `DNUHandlerResult` for its line; it prints
  `marked-handler:` in place of `dnu-handler:`.

### Not done, not verified

- Part 3 (the devices) is not part 2's.
- The default's text on the development image (4 673 072) has no
  ceiling to be read against; it is printed only.
- A product form of step 2's check (registers as scalars, no merged call
  site) was not built or measured.
- Which part of the `kajo` binary makes `arith` read 3 percent slower at
  equal instructions and an equal fastest launch was not found; the
  disassembly diff of the hot path's objects shows `interpret` the same.

### Found, not this module's

- Entering native code at every activation of a bound method multiplies
  the crossings into unbound callees by nine (1.77 to 15.5 million in the
  kernel's tests): what native code then sends to is mostly unbound, so a
  change of ADR 0015's rule 5 would want a wider subset beside it.
- `seeded` took 225 s against 45 in the previous tier because the seeded
  build compiles the changed core files again; the gate's own tests took
  40 s.

### Questions

1. For the owner, with step 2's ceiling: should the interpreter enter
   native code when it activates a bound method (a change of ADR 0015's
   rule 5)? The ceiling: 0.977 of the new default on the kernel's tests and
   0.831 on the development tests, with the crossings ninefold; the check
   in the form measured costs interpreted code 1.4 to 2.4 percent on the
   test rows. Recommended: not now; measure a product form of the check
   first (registers as scalars, out of `interpret`'s shared call site), and
   decide with the tier that compiles in the process, where the
   development tests' row is the one that gains.
2. Built as recommended: the closure with every special selector is an
   option no default chooses (`--subset callees,special=all,depth=all`:
   0.749 of C on the kernel's tests, 0.665 to 0.668 on the development
   tests, +59.0 percent of text). Whether it becomes the default is the
   owner's.
3. The narrower form (`=` and `size`, +1.02 percent of text) also passes
   the rule, with a smaller gain on the kernel's tests (0.914 to 0.917
   against 0.906). Recommended: keep the three.

## Part 3 as measured

Measured 2026-12-10 by a build agent from
`~/kajo-scratch/product-config/prompt-part-3.md`, start 929fb50 (final
code commit e42e60d), on the iPhone 13 Pro and the iPad Pro 12.9 (3rd
generation), from the Mac mini with swift.org 6.4.2 first on PATH. Raw
files are under `~/kajo-scratch/product-config/part3/` and are named
relative to it. The rule is `rule.txt` (written 06:31:31, `rule-time.txt`);
no addendum. Nothing of the product changed.

### Not met, or weaker than asked, said first

- The devices read the kernel's tests only. The development image's tests
  are not in the shell's bundle and were not added.
- Each device ran two blocks; neither needed a third (D4 did not apply).
- The iPhone's block 2 ran mostly at "fair" (42 of 50 launches), after a
  wait of three probes (it started at "nominal"). By S2 both readings
  agree, so the verdict holds; the block is still not a "nominal" block.
- The Mac was not silent: `mediaanalysisd` at 272 percent at the iPhone's
  block 1 start and `corespotlightd` at 128 percent at the iPad's block 1
  end (`iphone/blocks.log`, `ipad/blocks.log`). The devices' own timing is
  not the Mac's; the record says it.

### The patch

`device.diff` (on 929fb50; never committed; the scratch clone `tree/`)
changes three files:
- `apps/Shared/build-images.sh`: under `KAJO_SHELL_AOT=1` the image phase
  also makes, for `kernel.img`, the start's module (`--subset callees`,
  `kernel.img.O.native.dylib`), the same object linked a second time
  (`kernel.img.O2.native.dylib`) and the closure's (`--subset
  callees,special=all,depth=all`, `kernel.img.CL.native.dylib`), and writes
  `kajo aot`'s lines and the objects' hashes to `KAJO_AOT_LOG`.
- `Sources/KajoShellCore/Runtime.swift`: `native=<name>` binds
  `<image>.<name>.native.dylib`; `native=1` still binds the default's
  module (N).
- `Sources/KajoShellCore/Modes.swift`: the tests mode's result line adds
  `us_sel` (the sum of `us` over passed tests not named in the launch
  argument `exclude=`, here the three that sleep), `n_sel`, the workers'
  cycles and instructions over the test run (`w_cycles`, `w_instr`, from
  the per-thread counters), the workers' clock on performance cores
  (`workers_p_ghz`), the module's method count and bound methods, the
  process's rusage and `thermal_end`.

The bundled kernel image's modules, from the image phase of each device
build (`iphone/aot.txt`, `ipad/aot.txt`, target `arm64-apple-ios18.0`):
N 1207 methods, O and O2 1165, CL 2203, the plain image's counts.

### The Mac check

`mac-check/summary.txt`, one launch an arm, `mode=tests workers=1`. The
working tree's own shell: total 271, passed 271 (`plain.txt`). The patched
shell: total 271, passed 271, failed 0 in every arm, `n_sel=268`; each arm
bound the module it names (`native=loaded kernel.img.O.native.dylib`,
`.O2.`, `kernel.img.native.dylib`, `.CL.`; `patched-binds.txt`) with 1165,
1165, 1207 and 2203 methods generated.

### The blocks

`scripts/build.sh` built and installed each device's bundle once through
the tree's own `scripts/device.sh`; `scripts/blocks.sh` ran each block: a
wait for "nominal" (a golden `fib` probe a minute), ten runs of the five
arms rotated, then the controls. `scripts/table.py` reads the rule's
clauses by name (`iphone/table.txt`, `ipad/table.txt`; the verdict files
`verdict-iphone.txt`, `verdict-ipad.txt`, made by `scripts/verdicts.sh`);
`arms.txt` has every arm's ten values. Every launch of every arm passed
271 of 271 and selected 268 (V4); no launch failed or hung. No launch was
above 1.08 times its arm's fastest (S3: 0 on both devices). O2 over O read
0.999 to 1.001 in time and cycles in every block, so s_d is the floor,
0.015, everywhere.

The kernel's 268 tests, medians of ten (ms, the sum of `us`):

| device, block | time | start states | I | O | O2 | N | CL | N/O time | N/O cycles | verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| iPhone 1 | 06:42 to 06:53 | 40 nominal, 10 fair | 5602 | 5117 | 5120 | 4634 | 3890 | 0.906 | 0.902 | GAINS |
| iPhone 2 | 06:53 to 07:06 | 8 nominal, 42 fair | 5701 | 5219 | 5213 | 4702 | 3949 | 0.901 | 0.904 | GAINS |
| iPad 1 | 07:08 to 07:21 | 50 nominal | 8048 | 7448 | 7449 | 6777 | 5810 | 0.910 | 0.909 | GAINS |
| iPad 2 | 07:21 to 07:35 | 50 nominal | 8044 | 7449 | 7444 | 6778 | 5807 | 0.910 | 0.910 | GAINS |

At the iPhone's most common state alone (S2): 0.903 and 0.902 in block 1
(nominal), 0.901 and 0.904 in block 2 (fair); the readings agree (A). The
spread of an arm's ten launches is at most 1.056 of its fastest on the
iPhone and 1.008 on the iPad.

**Verdicts.** iPhone: GAINS, GAINS, so D1, "the default stands on the
device". iPad: GAINS, GAINS, D1. Read apart (D5). The Mac's 0.906
(decision 94) is seen on both devices: 0.901 to 0.910.

### Native against interpreted (X)

Over I, medians of ten (time, cycles, instructions, clock):

| device, block | N/I | O/I |
|---|---|---|
| iPhone 1 | 0.827, 0.808, 0.960, 0.976 | 0.913, 0.895, 1.053, 0.979 |
| iPhone 2 | 0.825, 0.808, 0.960, 0.982 | 0.915, 0.894, 1.053, 0.979 |
| iPad 1 | 0.842, 0.843, 0.960, 0.996 | 0.925, 0.927, 1.053, 0.996 |
| iPad 2 | 0.843, 0.844, 0.960, 0.996 | 0.926, 0.927, 1.053, 0.996 |

N is no slower than interpreted in every block (at most 1.015 allowed).
On the iPhone the workers' clock under native code is 1.8 to 2.4
percent below the interpreter's (decision 91's, known); on the iPad 0.4 percent.
The start's module executes 5.3 percent more instructions than the
interpreter on these tests; the default's 4 percent fewer.

### The closure (printed, decides nothing)

CL over N: 0.839 and 0.840 in time on the iPhone (cycles 0.826), 0.857 on
the iPad (cycles 0.857 and 0.858); CL over I 0.693 to 0.694 and 0.722. On
the Mac it read 0.749 of the start (decision 94); here CL over O reads
0.757 to 0.760 on the iPhone and 0.780 on the iPad.

### The controls (V5)

Golden, three launches an arm after each block, N over I in median ms:
`fib` 0.303 and 0.305 on the iPhone (at "fair"), 0.273 and 0.261 on the
iPad; `walk` 1.016 and 1.017 on the iPhone (cycles 0.977 and 0.978,
instructions 1.129 and 1.130, clock 0.961 and 0.964; all at "fair"), 0.889
and 0.889 on the iPad. Every checksum was right.

### Deviations

- V2's value is summed in the app (`us_sel`, with the three sleepers named
  in `exclude=`), not from the NDJSON; the shell still runs all 271 tests.
- S3 is applied in A on the iPad only, as its title says, and printed for
  the iPhone; no launch reached it, so it changed nothing.
- C's "both within 0.005 of the bound" is read as each ratio within 0.005
  of 1 + s_d; no block came near.
- The controls' clock is the process's (`ru_p_ghz`); the golden mode has no
  worker clock.
- The Mac check is one launch an arm.
(`notes.txt` has each.)

### Not done, not verified

- The development image's tests on the devices.
- A third block on either device (not allowed by D4 when D1 holds).
- Why the iPhone's native `walk` is still 1.016 of interpreted in time at
  "fair" (decision 92 read 1.015 and 1.027); a control here, not a row.

### Found, not this part's

- On the devices the start's module runs more instructions than the
  interpreter on the kernel's tests (1.053) and still takes 0.89 to 0.93
  of its cycles; the default's runs fewer (0.960).
- The shells' tests mode had no worker cycles, clock or end thermal state;
  the patch adds them for this part only.

### Restore

Both devices got the working tree's plain shell (929fb50, no
`KAJO_SHELL_AOT`, no patch; no native module in the bundle) through
`scripts/device.sh build`, rc 0 each (`restore.txt`).

### The main session's check of part 3

Read from the raw rows with a reader of its own
(`~/kajo-scratch/product-config/verify3/`): every ratio above is the
table's to three digits, every launch passed 271 of 271 and bound the
module its arm names, the arms rotate, and `us_sel` equals the sum over
part 1's list of 268 from each launch's event stream in 200 of 200
launches. One sentence above is wrong: `workers_n=1` does not hold on
every launch. Two launches of 200 (the iPhone's block 1, O2, run 5;
block 2, N, run 8) print `workers_n=0 w_cycles=0`, and `scripts/table.py`
took the zeros into the medians of cycles; with the two rows dropped, or
with the process's cycles, no ratio moves in the third digit. Decision
95 has it.
