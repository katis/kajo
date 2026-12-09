# The product's configuration on real Smalltalk code: measure, then fix

## Status

Brief, 2026-12-10, by the main session while the owner was away. The
owner, 2026-12-09, on decision 91's second question (a measurement of
where the product's configuration spends the kernel's tests): "yeah,
measure and fix". So this is the next planned module, ahead of compiling
in the process. Part 1 measures and builds nothing of the product; parts
2 and 3 are written here as proposed and are revised from what part 1
prints before any agent starts them. The owner may reverse each choice
below.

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

In progress (build agent, 2026-12-10, start a4c8d79). Raw files are under
`~/kajo-scratch/product-config/` and named relative to it.

### Item 1: the measure, the start against itself

Five rotated runs, 1 worker, arms I (interpreted), C and C2 (the start's
product configuration, twice), F (`--full`), 00:56:53 to 01:04:05
(`part1/item1/raw.txt`, `table.md`, `scripts/measure.sh`, `table1.py`).
Rows: the twelve kernels; the kernel's tests without the three that sleep
(268 tests by name); the development image's own 95 tests (tools/ and
types/); each with an empty run of the same process.

| row | P/I time | P/I instr | F/I time | F/I instr | F/C time | C2/C time | C2/C cycles |
|---|--:|--:|--:|--:|--:|--:|--:|
| kernel's tests (268) | 0.899 | 1.050 | 0.648 | 0.925 | 0.721 | 0.998 | 0.998 |
| development image's tests (95) | 0.966 | 1.032 | 0.642 | 0.946 | 0.664 | 0.978 | 0.986 |

The spread of the twelve kernels: s = 0.0256 in ms, 0.0084 in cycles.

### Item 4: the rule

`rule.txt` (copy `part1/item4/rule.txt`), written at 01:04:30
(`rule-time.txt`), after item 1's control arms and before any lever was
built or measured.
