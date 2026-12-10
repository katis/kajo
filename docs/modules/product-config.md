# The product's configuration on real Smalltalk code: measure, then fix

## Status

Brief, 2026-12-10, by the main session while the owner was away. The
owner, 2026-12-09, on decision 91's second question (a measurement of
where the product's configuration spends the kernel's tests): "yeah,
measure and fix". So this is the next planned module, ahead of compiling
in the process. Part 1 is measured (2026-12-10, decision 93, "Part 1 as
measured" below). Parts 2 and 3 are revised from it at the end of this
file ("Parts 2 and 3 as revised after part 1"), which is what a build
agent builds. The owner may reverse each choice below.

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
